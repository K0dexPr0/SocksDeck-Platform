import React, { useEffect, useState } from 'react';
import {BrowserRouter as Router, Routes, Route, Link} from 'react-router-dom';
import { apiFetch } from './api';
import AuthInit from './AuthInit.jsx';
import Login from './components/Login.jsx';
import Dashboard from './components/Dashboard.jsx';
import Users from './components/Users.jsx';
import QuotaEditor from './components/QuotaEditor.jsx';

function App() {
  const [tenantId, setTenantId] = useState('');

  useEffect(() => {
    // Load tenants after auth
    const loadTenants = async () => {
      try {
        const tenants = await apiFetch('/api/v1/me/tenants');
        if (tenants && Array.isArray(tenants)) {
          setTenantId(tenants[0]?.tenantId || '');
        }
      } catch (err) {
        console.error('Error loading tenants:', err);
      }
    };
    
    // This runs once after AuthInit mounts
    loadTenants();
  }, []);

  return (
    <AuthInit>
      <Router>
        <nav className="navbar">
          <ul>
            <li><Link to="/">Login</Link></li>
            <li><Link to="/dashboard">Dashboard</Link></li>
            <li><Link to="/users">Users</Link></li>
            <li><Link to="/quota">Quotas</Link></li>
            <li><Link to="/metrics">Métricas</Link></li>
          </ul>
        </nav>

        <main className="main">
          <Routes>
            <Route path="/" element={<Login />} />
            <Route path="/dashboard" element={<Dashboard />} />
            <Route path="/users" element={<Users />} />
            <Route path="/quota" element={<QuotaEditor />} />
          </Routes>
        </main>
      </Router>
    </AuthInit>
  );
}

export default App;