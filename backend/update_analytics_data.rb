#!/usr/bin/ruby
# encoding: UTF-8

require '../../core/lib/recordandplayback'
require 'rubygems'
require 'optparse'
require 'yaml'
require 'json'

require File.expand_path('../../../lib/recordandplayback', __FILE__)

file = File.open('/var/log/bigbluebutton/post_events.log', File::WRONLY | File::APPEND | File::CREAT)
logger = Logger.new(file, 'weekly' )
logger.level = Logger::INFO
BigBlueButton.logger = logger

options = {}
OptionParser.new do |opts|
  opts.banner = 'Usage: ruby post_events/post_events.rb -m <meeting_id>'

  opts.on('-m', '--meeting-id MEETING_ID', 'meeting_id (required)') do |m|
    options[:meeting_id] = m
  end
end.parse!

raise 'Missing required -m option.' if options[:meeting_id].nil?

meeting_id = options[:meeting_id]

# This script lives in scripts/post_events
# while properties.yaml lives in scripts/
props = YAML.safe_load(File.open('../../core/scripts/bigbluebutton.yml'))

recording_dir = props['recording_dir']
events_dir = props['events_dir']
meeting_events_dir = "#{events_dir}/#{meeting_id}"
process_dir = "#{recording_dir}/process/events/#{meeting_id}"

#
# Put your code here
#
BigBlueButton.logger.info("Post Events for [#{meeting_id}] starts")

begin
  # Wait for learning dashboard data to be available (it may take a few seconds after meeting ends)
  path = '/var/bigbluebutton/learning-dashboard'
  meetingId = meeting_id
  max_wait_time = 120 # Maximum wait time in seconds
  wait_interval = 2 # Check every 2 seconds
  waited = 0
  learning_dashboard_ready = false
  
  # Check main folder first, then archive folder
  meeting_path = "#{path}/#{meetingId}"
  archive_meeting_path = "#{path}/archive/#{meetingId}"
  
  while waited < max_wait_time
    if Dir.exist?(meeting_path) || Dir.exist?(archive_meeting_path)
      # Check if learning_dashboard_data.json exists
      actual_path = Dir.exist?(meeting_path) ? meeting_path : archive_meeting_path
      token = Dir.glob("#{actual_path}/*").select { |f| File.directory?(f) }[0]&.split('/')&.pop
      if token && File.exist?("#{actual_path}/#{token}/learning_dashboard_data.json")
        learning_dashboard_ready = true
        BigBlueButton.logger.info("Learning dashboard data found for meeting [#{meeting_id}] after #{waited} seconds")
        break
      end
    end
    sleep(wait_interval)
    waited += wait_interval
    if waited % 10 == 0
      BigBlueButton.logger.info("Waiting for learning-dashboard data for #{meeting_id}... (#{waited}/#{max_wait_time} seconds)")
    end
  end
  
  if !learning_dashboard_ready
    BigBlueButton.logger.warn("Learning dashboard data not found for meeting [#{meeting_id}] after #{max_wait_time} seconds, proceeding anyway")
  end
  
  # Use the Node.js export script which handles both main and archive folders
  # and properly deduplicates and sorts the data
  export_script = '/usr/lib/node_modules/bigbluebutton-analytics/bin/utils/exportData.js'
  
  if File.exist?(export_script)
    # Run the export script to regenerate data.json with all meetings
    system("node #{export_script}")
    BigBlueButton.logger.info("Regenerated analytics data.json using exportData.js for meeting [#{meeting_id}]")
  else
    # Fallback to old method if export script doesn't exist
    path = '/var/bigbluebutton/learning-dashboard'
    meetingId = meeting_id
    
    # Check main folder first
    meeting_path = "#{path}/#{meetingId}"
    # If not found, check archive folder
    if !Dir.exist?(meeting_path)
      meeting_path = "#{path}/archive/#{meetingId}"
    end
    
    if Dir.exist?(meeting_path)
      token = Dir.glob("#{meeting_path}/*").select { |f| File.directory?(f) }[0]&.split('/')&.pop
      if token
        raw_data = JSON.parse(File.read("#{meeting_path}/#{token}/learning_dashboard_data.json"))
        name = raw_data["name"]
        createdOn = raw_data["createdOn"]
        endedOn = raw_data["endedOn"]
        
        analyticsData = JSON.parse(File.read('/var/www/bigbluebutton-default/analytics/data.json'))
        
        # Check if meeting already exists to avoid duplicates
        existing_index = analyticsData["analytics"].find_index { |a| a["meetingId"] == meetingId }
        
        data = {
          "name" => name,
          "meetingId" => meetingId,
          "token" => token,
          "createdOn" => createdOn,
          "endedOn" => endedOn
        }
        
        if existing_index
          analyticsData["analytics"][existing_index] = data
          BigBlueButton.logger.info("Updated existing data for meeting [#{meeting_id}]")
        else
          analyticsData["analytics"].push(data)
          BigBlueButton.logger.info("Added new data for meeting [#{meeting_id}]")
        end
        
        # Sort by createdOn descending (newest first)
        analyticsData["analytics"].sort! { |a, b| b["createdOn"] <=> a["createdOn"] }
        
        File.write('/var/www/bigbluebutton-default/analytics/data.json', analyticsData.to_json)
        BigBlueButton.logger.info("Updated data.json for meeting [#{meeting_id}]")
      else
        BigBlueButton.logger.warn("No token found for meeting [#{meeting_id}]")
      end
    else
      BigBlueButton.logger.warn("Meeting folder not found for [#{meeting_id}] in main or archive folder")
    end
  end
rescue => e
  BigBlueButton.logger.error("Error processing analytics data for meeting [#{meeting_id}]: #{e.message}")
  BigBlueButton.logger.error(e.backtrace.join("\n"))
end

BigBlueButton.logger.info("Post Events for [#{meeting_id}] ends")

exit 0