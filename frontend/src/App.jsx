import React from "react";
import SearchPage from "./pages/SearchPage";
import BrowsePage from "./pages/BrowsePage";
import LogsPage from "./pages/LogsPage";
import SettingsPage from "./pages/SettingsPage";

export default function App() {
  return (
    <div>
      <h1>eBay Analytics - Baseline v1</h1>
      <SearchPage />
      <BrowsePage />
      <LogsPage />
      <SettingsPage />
    </div>
  );
}
