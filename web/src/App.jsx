import React from 'react';
import {BrowserRouter as Router, Routes, Route} from 'react-router-dom';
import AuthInit from './AuthInit.jsx';
import HudLayout from './components/HudLayout.jsx';
import Dashboard from './components/Dashboard.jsx';
import Users from './components/Users.jsx';
import QuotaEditor from './components/QuotaEditor.jsx';
import EngineAccess from './components/EngineAccess.jsx';
import { I18nContext, useI18nProvider } from './i18n';

function App() {
  const i18n = useI18nProvider();
  return (
    <I18nContext.Provider value={i18n}>
      <AuthInit>
        <Router>
          <HudLayout>
            <Routes>
              <Route path="/" element={<Dashboard />} />
              <Route path="/dashboard" element={<Dashboard />} />
              <Route path="/users" element={<Users />} />
              <Route path="/quota" element={<QuotaEditor />} />
              <Route path="/access" element={<EngineAccess />} />
            </Routes>
          </HudLayout>
        </Router>
      </AuthInit>
    </I18nContext.Provider>
  );
}

export default App;
