import Tabels from "./components/table";
import { Space, Spin } from "antd";
import "./styles.css";
import { useEffect, useState } from "react";
import getData from './services/analytics.service'

export default function App() {
  const [data, setData] = useState([])
  const [loading, setLoading] = useState(true)
  
  const loadData = async () => {
    try {
      const res = await getData()
      if (res && Array.isArray(res)) {
        let soretdData = res.sort(function (a, b) {
          return b.createdOn - a.createdOn;
        });
        setData(soretdData)
      }
    } catch (error) {
      console.error('Error loading data:', error)
    } finally {
      setLoading(false)
    }
  }
  
  useEffect(() => {
    // Load data immediately
    loadData()
    
    // Set up auto-refresh every 30 seconds
    const interval = setInterval(() => {
      loadData()
    }, 30000) // 30 seconds
    
    // Cleanup interval on unmount
    return () => clearInterval(interval)
  }, [])
  return (
    <div className="App">
      {loading || !data || data.length === 0 ?
        <Space size="middle">
          <Spin size="large" style={{ color: '#6f42c1' }} />
        </Space> :
        <Tabels data={data} />
      }
    </div>
  );
}
