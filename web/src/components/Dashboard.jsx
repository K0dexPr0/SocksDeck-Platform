import React from 'react';
import { Link } from 'react-router-dom';

function Dashboard() {
  return (
    <div className="dashboard-container">
      <header>
        <h1>SocksDeck Admin Dashboard</h1>
        <nav>
          <Link to="/">Login</Link>
          <Link to="/users">Users</Link>
          <Link to="/quota">Quotas</Link>
          <Link to="/metrics">Metrics</Link>
        </nav>
      </header>
      <main>
        <h2>Welcome to the Dashboard</h2>
        <p>This is the unified admin dashboard.</p>
      </main>
    </div>
  );
}

export default Dashboard;