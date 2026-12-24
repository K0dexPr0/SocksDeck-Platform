import React, { useEffect, useState } from 'react';
import { useNavigate } from 'react-router-dom';
import { apiFetch } from '../api';

function QuotaEditor() {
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

  const handleUpdate = async (userId) => {
    const user = users.find(u => u.accountId.toString() === userId);
    if (!user) return;
    const newMax = window.prompt('Máximo de conexiones', String(user.maxConnections || ''));
    const newQuota = window.prompt('Cuota de datos (bytes)', String(user.dataQuotaBytes || ''));
    if (newMax === null && newQuota === null) return;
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

  if (loading) return <div>Cargando usuarios...</div>;
  if (error) return <div className="error">{error}</div>;

  return (
    <div className="quota-container">
      <h2>Editor de Cuotas</h2>
      <p>Modificar límites de conexiones y cuotas de datos por usuario</p>
      {users.length === 0 ? (
        <p>No hay usuarios registrados.</p>
      ) : (
        <table>
          <thead>
            <tr>
              <th>Email</th>
              <th>Conexiones máx.</th>
              <th>Cuota datos (MB)</th>
              <th>Usado (MB)</th>
              <th>Estado</th>
              <th>Acciones</th>
            </tr>
          </thead>
          <tbody>
            {users.map((user) => (
              <tr key={user.accountId}>
                <td>{user.email}</td>
                <td>{user.maxConnections}</td>
                <td>{user.dataQuotaBytes > 0 ? (user.dataQuotaBytes / 1024 / 1024).toFixed(2) : 'Sin límite'}</td>
                <td>{user.usedBytes > 0 ? (user.usedBytes / 1024 / 1024).toFixed(2) : '0 B'}</td>
                <td>{user.isEnabled ? 'Habilitado' : 'Deshabilitado'}</td>
                <td>
                  <button onClick={() => handleUpdate(user.accountId)} className="button button-primary">
                    Actualizar cuotas
                  </button>
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      )}
    </div>
  );
}

export default QuotaEditor;