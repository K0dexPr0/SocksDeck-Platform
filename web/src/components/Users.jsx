import React, { useEffect, useState } from 'react';
import { Link, useNavigate } from 'react-router-dom';
import { apiFetch } from '../api';

function Users() {
  const [users, setUsers] = useState([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState(null);
  const navigate = useNavigate();

  useEffect(() => {
    async function loadUsers() {
      try {
        setLoading(true);
        const data = await apiFetch('/api/v1/tenant/dashboard/users');
        setUsers(Array.isArray(data) ? data : []);
      } catch (err) {
        setError(err.message || 'Error cargando usuarios');
      } finally {
        setLoading(false);
      }
    }
    loadUsers();
  }, [navigate]);

  const handleEditQuota = async (userId, currentMax, currentQuota) => {
    const newMax = window.prompt('Nuevo máximo de conexiones', String(currentMax || ''));
    const newQuota = window.prompt('Nueva cuota de datos (bytes)', String(currentQuota || ''));
    if (newMax === null || newQuota === null) return;
    try {
      await apiFetch(`/api/v1/tenant/dashboard/users/${userId}/quotas`, {
        method: 'PUT',
        body: JSON.stringify({
          maxConnections: Number(newMax),
          dataQuotaBytes: Number(newQuota)
        })
      });
      alert('Cuotas actualizadas.');
      const refreshed = await apiFetch('/api/v1/tenant/dashboard/users');
      setUsers(Array.isArray(refreshed) ? refreshed : []);
    } catch (err) {
      alert('Error actualizando cuotas: ' + (err.message || err));
    }
  };

  const handleResetPassword = async (userId) => {
    const newPassword = window.prompt('Nueva contraseña (mínimo 8 caracteres):');
    if (newPassword === null || newPassword.length < 8) {
      alert('La contraseña debe tener al menos 8 caracteres.');
      return;
    }
    try {
      await apiFetch(`/api/v1/tenant/dashboard/users/${userId}/password`, {
        method: 'PUT',
        body: JSON.stringify({ newPassword })
      });
      alert('Contraseña restablecida.');
      const refreshed = await apiFetch('/api/v1/tenant/dashboard/users');
      setUsers(Array.isArray(refreshed) ? refreshed : []);
    } catch (err) {
      alert('Error restableciendo contraseña: ' + (err.message || err));
    }
  };

  if (loading) return <div>Cargando usuarios...</div>;
  if (error) return <div className="error">{error}</div>;

  return (
    <div className="users-container">
      <header>
        <h2>Usuarios</h2>
        <p>Gestión de usuarios del panel administrativo</p>
      </header>
      <nav className="back">
        <Link to="/">Volver</Link>
      </nav>
      {users.length === 0 ? (
        <p>No hay usuarios registrados.</p>
      ) : (
        <table>
          <thead>
            <tr>
              <th>Email</th>
              <th>Conexiones máx.</th>
              <th>Cuota datos</th>
              <th>Usado</th>
              <th>Estado</th>
              <th>Acciones</th>
            </tr>
          </thead>
          <tbody>
            {users.map((user) => (
              <tr key={user.accountId}>
                <td>{user.email}</td>
                <td>{user.maxConnections}</td>
                <td>{user.dataQuotaBytes > 0 ? (user.dataQuotaBytes / 1024 / 1024).toFixed(2) + ' MB' : 'Sin límite'}</td>
                <td>{user.usedBytes > 0 ? (user.usedBytes / 1024 / 1024).toFixed(2) + ' MB' : '0 B'}</td>
                <td>{user.isEnabled ? 'Habilitado' : 'Deshabilitado'}</td>
                <td>
                  <div style={{ display: 'flex', gap: '4px' }}>
                    {user.isEnabled ? (
                      <button onClick={() => handleResetPassword(user.accountId)} className="button button-small">Resetear pass</button>
                    ) : null}
                    <button onClick={() => handleEditQuota(user.accountId, user.maxConnections, user.dataQuotaBytes)} className="button button-small">Editar cuotas</button>
                  </div>
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      )}
    </div>
  );
}

export default Users;
