/**
 * SyncManager - A complete data synchronization system for web applications
 * Features:
 * - Real-time sync between devices via WebSocket
 * - Offline operation with automatic sync on reconnection
 * - Conflict resolution using timestamp-based last-write-wins
 * - Easy integration with any web app
 */
class SyncManager {
  constructor(serverUrl, localStorageKey = 'syncData') {
    this.serverUrl = serverUrl;
    this.localStorageKey = localStorageKey;
    this.ws = null;
    this.data = {};
    this.pendingChanges = [];
    this.isOnline = navigator.onLine;
    this.lastSyncTimestamp = 0;

    // Monitor online/offline status
    window.addEventListener('online', () => this.handleOnline());
    window.addEventListener('offline', () => this.handleOffline());

    // Load local data on initialization
    this.loadLocally();
  }

  /**
   * Establish WebSocket connection for real-time sync
   */
  connect() {
    if (this.ws && this.ws.readyState === WebSocket.OPEN) return;

    this.ws = new WebSocket(this.serverUrl);

    this.ws.onopen = () => {
      console.log('SyncManager: Connected to server');
      this.syncPendingChanges();
    };

    this.ws.onmessage = (event) => {
      const update = JSON.parse(event.data);
      this.receiveUpdate(update);
    };

    this.ws.onclose = () => {
      console.log('SyncManager: Disconnected from server');
      // Auto-reconnect after 5 seconds
      setTimeout(() => this.connect(), 5000);
    };

    this.ws.onerror = (error) => {
      console.error('SyncManager: WebSocket error', error);
    };
  }

  /**
   * Monitor changes in a data object using Proxy
   * @param {Object} data - The data object to monitor
   */
  monitorData(data) {
    this.data = new Proxy(data, {
      set: (target, property, value) => {
        const change = {
          type: 'update',
          property,
          value,
          timestamp: Date.now(),
          clientId: this.getClientId()
        };

        target[property] = value;
        this.handleChange(change);
        return true;
      },
      deleteProperty: (target, property) => {
        const change = {
          type: 'delete',
          property,
          timestamp: Date.now(),
          clientId: this.getClientId()
        };

        delete target[property];
        this.handleChange(change);
        return true;
      }
    });

    return this.data;
  }

  /**
   * Handle a data change
   * @param {Object} change - The change object
   */
  handleChange(change) {
    if (this.isOnline && this.ws && this.ws.readyState === WebSocket.OPEN) {
      this.sendUpdate(change);
    } else {
      this.pendingChanges.push(change);
    }
    this.saveLocally();
  }

  /**
   * Send update to server
   * @param {Object} change - The change to send
   */
  sendUpdate(change) {
    if (this.ws && this.ws.readyState === WebSocket.OPEN) {
      this.ws.send(JSON.stringify(change));
    }
  }

  /**
   * Receive and apply update from server
   * @param {Object} update - The incoming update
   */
  receiveUpdate(update) {
    // Skip if update is from this client
    if (update.clientId === this.getClientId()) return;

    // Conflict resolution: last-write-wins based on timestamp
    if (update.timestamp > this.lastSyncTimestamp) {
      if (update.type === 'update') {
        this.data[update.property] = update.value;
      } else if (update.type === 'delete') {
        delete this.data[update.property];
      }
      this.lastSyncTimestamp = update.timestamp;
      this.saveLocally();
      // Notify app of data change (you can customize this)
      this.onDataChange && this.onDataChange(update);
    }
  }

  /**
   * Handle going online
   */
  handleOnline() {
    this.isOnline = true;
    this.connect();
  }

  /**
   * Handle going offline
   */
  handleOffline() {
    this.isOnline = false;
  }

  /**
   * Sync pending changes when reconnected
   */
  syncPendingChanges() {
    while (this.pendingChanges.length > 0) {
      const change = this.pendingChanges.shift();
      this.sendUpdate(change);
    }
  }

  /**
   * Save data to localStorage
   */
  saveLocally() {
    try {
      const dataToSave = {
        data: this.data,
        timestamp: this.lastSyncTimestamp
      };
      localStorage.setItem(this.localStorageKey, JSON.stringify(dataToSave));
    } catch (error) {
      console.error('SyncManager: Error saving to localStorage', error);
    }
  }

  /**
   * Load data from localStorage
   */
  loadLocally() {
    try {
      const saved = localStorage.getItem(this.localStorageKey);
      if (saved) {
        const parsed = JSON.parse(saved);
        this.data = parsed.data || {};
        this.lastSyncTimestamp = parsed.timestamp || 0;
      }
    } catch (error) {
      console.error('SyncManager: Error loading from localStorage', error);
    }
  }

  /**
   * Get unique client ID (using localStorage)
   */
  getClientId() {
    let clientId = localStorage.getItem('syncClientId');
    if (!clientId) {
      clientId = 'client_' + Date.now() + '_' + Math.random().toString(36).substr(2, 9);
      localStorage.setItem('syncClientId', clientId);
    }
    return clientId;
  }

  /**
   * Callback for data changes (can be overridden by app)
   */
  onDataChange(update) {
    // Override this in your app to handle data changes
    console.log('SyncManager: Data changed', update);
  }

  /**
   * Disconnect from server
   */
  disconnect() {
    if (this.ws) {
      this.ws.close();
    }
  }
}

// Export for use in other modules
if (typeof module !== 'undefined' && module.exports) {
  module.exports = SyncManager;
} else if (typeof window !== 'undefined') {
  window.SyncManager = SyncManager;
}
