#!/usr/bin/env node

const fs = require('fs-extra')
const path = require('path')
const ANALYTICS_FOLDER_PATH = '/var/bigbluebutton/learning-dashboard'
const ARCHIVE_FOLDER_PATH = '/var/bigbluebutton/learning-dashboard/archive'
const RECORDING_STATUS_RECORDED = '/var/bigbluebutton/recording/status/recorded'
const RECORDING_STATUS_ARCHIVED = '/var/bigbluebutton/recording/status/archived'

const data = {
    analytics: []
}

function checkRecordingExists(meetingId) {
    try {
        // Check if recording exists in recorded status
        const recordedFile = path.join(RECORDING_STATUS_RECORDED, meetingId)
        if (fs.existsSync(recordedFile)) {
            return true
        }
        
        // Check if there's a .norecord file in archived (means no recording)
        const noRecordFile = path.join(RECORDING_STATUS_ARCHIVED, meetingId + '.norecord')
        if (fs.existsSync(noRecordFile)) {
            return false
        }
        
        // Check if recording directory exists in raw with actual content
        const rawRecordingPath = path.join('/var/bigbluebutton/recording/raw', meetingId)
        if (fs.existsSync(rawRecordingPath)) {
            // Check if there are actual recording files (not just empty directory)
            const files = fs.readdirSync(rawRecordingPath)
            if (files.length > 0) {
                // Check if there's a presentation or video folder with content
                const hasContent = files.some(file => {
                    const filePath = path.join(rawRecordingPath, file)
                    const stat = fs.statSync(filePath)
                    if (stat.isDirectory()) {
                        const subFiles = fs.readdirSync(filePath)
                        return subFiles.length > 0
                    }
                    return true
                })
                return hasContent
            }
        }
        
        return false
    } catch (error) {
        // If we can't determine, assume no recording
        return false
    }
}

function processMeetingFolder(folderPath, meetingId) {
    try {
        let token
        if (meetingId.length > 40) {
            const meetingPath = path.join(folderPath, meetingId)
            if (!fs.existsSync(meetingPath)) return
            
            const tokens = fs.readdirSync(meetingPath).filter(item => {
                const itemPath = path.join(meetingPath, item)
                return fs.statSync(itemPath).isDirectory()
            })
            
            if (tokens && tokens.length > 0) {
                token = tokens[0]
                const dataFile = path.join(meetingPath, token, 'learning_dashboard_data.json')
                
                if (fs.existsSync(dataFile)) {
                    const raw_data = fs.readJsonSync(dataFile)

                    const name = raw_data.name
                    const createdOn = raw_data.createdOn
                    const endedOn = raw_data.endedOn
                    
                    // Check if recording exists
                    const hasRecording = checkRecordingExists(meetingId)

                    data.analytics.push({ name, createdOn, endedOn, token: token, meetingId, hasRecording })
                }
            }
        }
    } catch (error) {
        console.error(`Error processing meeting ${meetingId}:`, error.message)
    }
}

// Process main folder
if (fs.existsSync(ANALYTICS_FOLDER_PATH)) {
    fs.readdirSync(ANALYTICS_FOLDER_PATH).forEach(function (meetingId) {
        if (meetingId !== 'archive') {
            processMeetingFolder(ANALYTICS_FOLDER_PATH, meetingId)
        }
    })
}

// Process archive folder
if (fs.existsSync(ARCHIVE_FOLDER_PATH)) {
    fs.readdirSync(ARCHIVE_FOLDER_PATH).forEach(function (meetingId) {
        processMeetingFolder(ARCHIVE_FOLDER_PATH, meetingId)
    })
}

// Deduplicate by meetingId - keep the one with the latest createdOn
const meetingMap = new Map()
data.analytics.forEach(meeting => {
    const existing = meetingMap.get(meeting.meetingId)
    if (!existing || meeting.createdOn > existing.createdOn) {
        meetingMap.set(meeting.meetingId, meeting)
    }
})

// Convert map back to array and sort by createdOn descending
const deduplicatedData = {
    analytics: Array.from(meetingMap.values()).sort((a, b) => b.createdOn - a.createdOn)
}

fs.writeJsonSync('/var/www/bigbluebutton-default/analytics/data.json', deduplicatedData)
