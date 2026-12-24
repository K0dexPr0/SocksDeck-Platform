import React from 'react';
import {BrowserRouter as Router, Routes, Route, Link} from 'react-router-dom';
import AuthInit from './AuthInit.jsx';
import Login from './components/Login.jsx';
import Dashboard from './components/Dashboard.jsx';
import Users from './components/Users.jsx';
import QuotaEditor from './components/QuotaEditor.jsx';

function App() {
  return (
    <AuthInit>
      <Router>
        <nav className="navbar">
          <ul>
            <li><Link to="/">Login</Link></li>
            <li><Link to="/dashboard">Dashboard</Link></li>
            <li><Link to="/users">Users</Link></li>
            <li><Link to="/quota">Quotas</Link></li>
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
