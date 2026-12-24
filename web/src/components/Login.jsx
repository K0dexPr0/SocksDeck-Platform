import React from 'react';

function Login() {
  return (
    <div className="login-container">
      <h1>SocksDeck Admin Dashboard</h1>
      <p>Welcome to the unified admin panel</p>
      <button onClick={() => window.location.href = '/dashboard'}>Go to Dashboard</button>
    </div>
  );
}

export default Login;