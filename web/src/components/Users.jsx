import React from 'react';
import { Link } from 'react-router-dom';

function Users() {
  return (
    <div className="users-container">
      <header>
        <h2>Users</h2>
        <p>User management panel.</p>
      </header>
      <nav className="back">
        <Link to="/">Back</Link>
      </nav>
    </div>
  );
}

export default Users;