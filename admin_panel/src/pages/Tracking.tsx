import React, { useEffect, useMemo, useRef, useState } from 'react';
import L from 'leaflet';
import { subscribeDrivers, subscribeOrders, subscribeUsers } from '../services/firestoreService';
import { DriverProfile, OrderItem, UserProfile } from '../types/models';
import { Truck, MapPin, Phone, Clock, Building2, Navigation, Search, X, User } from 'lucide-react';
import { Badge } from '../components/common/Badge';

const extractRealDriverCoords = (driver: DriverProfile): { lat: number; lng: number } | null => {
  const lat =
    driver.currentLocation?.latitude ??
    driver.driverLatitude ??
    driver.driver_latitude ??
    driver.latitude;
  const lng =
    driver.currentLocation?.longitude ??
    driver.driverLongitude ??
    driver.driver_longitude ??
    driver.longitude;

  if (
    typeof lat === 'number' &&
    typeof lng === 'number' &&
    !Number.isNaN(lat) &&
    !Number.isNaN(lng) &&
    (Math.abs(lat) > 0.001 || Math.abs(lng) > 0.001)
  ) {
    return { lat, lng };
  }
  return null;
};

const extractRealUserCoords = (user: UserProfile): { lat: number; lng: number } | null => {
  const u: any = user;
  const lat = u.currentLocation?.latitude ?? u.latitude ?? u.user_latitude ?? u.lat;
  const lng = u.currentLocation?.longitude ?? u.longitude ?? u.user_longitude ?? u.lng;
  if (
    typeof lat === 'number' &&
    typeof lng === 'number' &&
    !Number.isNaN(lat) &&
    !Number.isNaN(lng) &&
    (Math.abs(lat) > 0.001 || Math.abs(lng) > 0.001)
  ) {
    return { lat, lng };
  }
  return null;
};

const buildUserMarkerIcon = () => {
  return L.divIcon({
    className: 'custom-user-icon',
    html: `<div style="background-color: #8b5cf6; width: 38px; height: 38px; border-radius: 50%; display: flex; align-items: center; justify-content: center; border: 3px solid white; box-shadow: 0 4px 12px rgba(139,92,246,0.45);">
      <svg xmlns="http://www.w3.org/2000/svg" width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="white" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><path d="M20 21v-2a4 4 0 0 0-4-4H8a4 4 0 0 0-4 4v2"></path><circle cx="12" cy="7" r="4"></circle></svg>
    </div>`,
    iconSize: [38, 38],
    iconAnchor: [19, 19],
  });
};

const PRESENCE_STALE_MS = 120 * 1000; // 2-minute heartbeat threshold

const isDriverGenuinelyOnline = (driver: DriverProfile, nowMs: number): boolean => {
  const d: any = driver;
  const statusStr = String(d.status || '').toLowerCase().trim();
  const availStr = String(d.availabilityStatus || d.availability_status || '').toLowerCase().trim();
  if (statusStr === 'blocked' || statusStr === 'suspended') return false;
  if (d.manual_offline === true || availStr === 'offline') return false;
  if (extractRealDriverCoords(driver) === null) return false;
  const hbCandidates = [
    parseTimestampMs(d.last_heartbeat ?? d.lastHeartbeat),
    parseTimestampMs(d.last_seen),
    parseTimestampMs(d.last_location_update ?? d.lastLocationUpdate ?? d.currentLocation?.updatedAt),
  ].filter((t): t is number => t !== null);
  const latestHbMs = hbCandidates.length > 0 ? Math.max(...hbCandidates) : null;
  if (!latestHbMs) return false;
  return nowMs - latestHbMs <= PRESENCE_STALE_MS;
};

const parseTimestampMs = (ts: any): number | null => {
  if (!ts) return null;
  if (typeof ts.toMillis === 'function') return ts.toMillis();
  if (typeof ts.toDate === 'function') return ts.toDate().getTime();
  if (typeof ts.seconds === 'number') return ts.seconds * 1000;
  if (typeof ts === 'string' || typeof ts === 'number') {
    const ms = new Date(ts).getTime();
    return Number.isNaN(ms) ? null : ms;
  }
  return null;
};

const formatLastUpdate = (ts: any, nowMs: number): string => {
  const ms = parseTimestampMs(ts);
  if (!ms) return 'No GPS timestamp';
  const diffSec = Math.max(0, Math.floor((nowMs - ms) / 1000));
  if (diffSec < 12) return 'Just now';
  if (diffSec < 60) return `${diffSec}s ago`;
  const diffMin = Math.floor(diffSec / 60);
  if (diffMin < 60) return `${diffMin}m ago`;
  return new Date(ms).toLocaleString('en-PK', {
    day: '2-digit',
    month: 'short',
    hour: '2-digit',
    minute: '2-digit',
  });
};

const buildMarkerIcon = (status: string, isSelected: boolean) => {
  const s = status.toLowerCase();
  const bg =
    s === 'on_ride' || s === 'in_transit' || s === 'on-trip'
      ? '#0284c7'
      : s === 'offline' || s === 'blocked'
      ? '#64748b'
      : '#10b981';
  const size = isSelected ? 40 : 34;
  return L.divIcon({
    className: 'custom-truck-icon',
    html: `<div style="background-color: ${bg}; width: ${size}px; height: ${size}px; border-radius: 50%; display: flex; align-items: center; justify-content: center; border: ${isSelected ? '3px' : '2px'} solid white; box-shadow: 0 4px 12px rgba(2,132,199,0.45); transition: all 0.3s ease;">
      <svg xmlns="http://www.w3.org/2000/svg" width="${isSelected ? 20 : 18}" height="${isSelected ? 20 : 18}" viewBox="0 0 24 24" fill="none" stroke="white" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><rect x="1" y="3" width="15" height="13"></rect><polygon points="16 8 20 8 23 11 23 16 16 16 16 8"></polygon><circle cx="5.5" cy="18.5" r="2.5"></circle><circle cx="18.5" cy="18.5" r="2.5"></circle></svg>
    </div>`,
    iconSize: [size, size],
    iconAnchor: [size / 2, size / 2],
  });
};

export const Tracking: React.FC = () => {
  const mapContainerRef = useRef<HTMLDivElement>(null);
  const mapInstanceRef = useRef<L.Map | null>(null);
  const markersRef = useRef<{ [driverId: string]: L.Marker }>({});
  const userMarkerRef = useRef<L.Marker | null>(null);

  const [drivers, setDrivers] = useState<DriverProfile[]>([]);
  const [users, setUsers] = useState<UserProfile[]>([]);
  const [, setOrders] = useState<OrderItem[]>([]);
  const [selectedDriverId, setSelectedDriverId] = useState<string | null>(null);
  const [selectedUserId, setSelectedUserId] = useState<string | null>(null);
  const [searchQuery, setSearchQuery] = useState('');
  const [nowMs, setNowMs] = useState<number>(Date.now());

  const driversWithLiveGps = useMemo(
    () => drivers.filter((d) => isDriverGenuinelyOnline(d, nowMs)),
    [drivers, nowMs]
  );

  const selectedDriver = useMemo(
    () => drivers.find((d) => d.id === selectedDriverId) || null,
    [drivers, selectedDriverId]
  );

  const selectedUser = useMemo(
    () => users.find((u) => u.id === selectedUserId) || null,
    [users, selectedUserId]
  );

  const searchResults = useMemo(() => {
    const q = searchQuery.trim().toLowerCase();
    if (!q) return [];

    const matchedUsers = users
      .filter((u) => {
        const name = (u.name || u.fullName || '').toLowerCase();
        return name.includes(q);
      })
      .map((u) => {
        const coords = extractRealUserCoords(u);
        const rawTs = (u as any).lastLocationUpdate || (u as any).last_location_update || u.updatedAt;
        const statusStr = coords ? ((u.status || '').toLowerCase() === 'offline' ? 'Offline' : 'Online') : 'Location Unavailable';
        return {
          uid: u.id,
          role: 'User' as const,
          name: u.name || u.fullName || 'User',
          phone: u.phone || u.phoneNumber || '',
          coords,
          statusLabel: statusStr,
          lastUpdate: rawTs,
          rawUser: u,
        };
      });

    const matchedDrivers = drivers
      .filter((d) => {
        const name = (d.name || d.fullName || (d as any).driver_name || '').toLowerCase();
        return name.includes(q);
      })
      .map((d) => {
        const coords = extractRealDriverCoords(d);
        const rawTs = d.lastLocationUpdate || d.last_location_update || d.updatedAt;
        const statusStr = !coords
          ? 'Location Unavailable'
          : isDriverGenuinelyOnline(d, nowMs)
          ? 'Online'
          : 'Offline';
        return {
          uid: d.id,
          role: 'Driver' as const,
          name: d.name || d.fullName || (d as any).driver_name || 'Driver',
          phone: d.phone || '',
          coords,
          statusLabel: statusStr,
          lastUpdate: rawTs,
          rawDriver: d,
        };
      });

    return [...matchedUsers, ...matchedDrivers];
  }, [searchQuery, users, drivers]);

  // Tick every 5s so "last updated X seconds ago" stays accurate live
  useEffect(() => {
    const id = window.setInterval(() => setNowMs(Date.now()), 5000);
    return () => window.clearInterval(id);
  }, []);

  // Initialize Leaflet Map once (defaults view to Pakistan region until a real driver marker is focused)
  useEffect(() => {
    if (!mapContainerRef.current || mapInstanceRef.current) return;

    const map = L.map(mapContainerRef.current).setView([31.5204, 73.0], 6);
    L.tileLayer('https://{s}.tile.openstreetmap.org/{z}/{x}/{y}.png', {
      attribution: '&copy; OpenStreetMap contributors',
      maxZoom: 19,
    }).addTo(map);

    mapInstanceRef.current = map;

    return () => {
      map.remove();
      mapInstanceRef.current = null;
    };
  }, []);

  // Subscribe to real-time driver & user updates from Firestore
  useEffect(() => {
    const unsubDrivers = subscribeDrivers((data) => {
      setDrivers(data);
    });

    const unsubUsers = subscribeUsers((data) => {
      setUsers(data);
    });

    const unsubOrders = subscribeOrders((data) => {
      setOrders(data);
    });

    return () => {
      unsubDrivers();
      unsubUsers();
      unsubOrders();
    };
  }, []);

  // Smoothly update existing markers in-place whenever Firestore coordinates change (preserves open popups)
  useEffect(() => {
    const map = mapInstanceRef.current;
    if (!map) return;

    const activeIds = new Set<string>();

    drivers.forEach((driver) => {
      const coords = extractRealDriverCoords(driver);
      if (!coords) return;

      activeIds.add(driver.id);
      const genuinelyOnline = isDriverGenuinelyOnline(driver, nowMs);
      const rawStatus = !genuinelyOnline
        ? 'offline'
        : (driver.availabilityStatus || driver.status || 'online').toString();
      const isSelected = selectedDriverId === driver.id;
      const icon = buildMarkerIcon(rawStatus, isSelected);
      const addressLine = driver.currentAddress || driver.current_address || 'Address lookup pending';
      const updatedLabel = formatLastUpdate(
        driver.lastLocationUpdate || driver.last_location_update || driver.updatedAt,
        nowMs
      );

      const popupContent = `
        <div style="font-family: inherit; padding: 4px; color: #0f172a; min-width: 210px;">
          <h4 style="margin: 0; font-weight: 700; font-size: 13px;">${driver.name || driver.fullName || 'Fleet Driver'}</h4>
          <p style="margin: 2px 0 0; font-size: 11px; color: #475569;">${driver.vehicleType || 'Vehicle'} • Plate: ${driver.vehicleNumber || 'N/A'}</p>
          <p style="margin: 2px 0 0; font-size: 11px; color: #475569;">Broker: ${driver.brokerName || 'Unassigned'}</p>
          <p style="margin: 4px 0 0; font-size: 11px; color: #0f172a; font-weight: 500;">${addressLine}</p>
          <p style="margin: 2px 0 0; font-size: 10px; color: #64748b;">GPS: ${coords.lat.toFixed(5)}, ${coords.lng.toFixed(5)}</p>
          <div style="margin-top: 6px; padding-top: 4px; border-top: 1px solid #e2e8f0; font-size: 10px; font-weight: 600; color: #0369a1;">
            Status: ${genuinelyOnline ? (rawStatus === 'on_ride' ? 'On Active Trip' : 'Online / Available') : 'Offline'} • Updated: ${updatedLabel}
          </div>
        </div>
      `;

      const existingMarker = markersRef.current[driver.id];
      if (existingMarker) {
        existingMarker.setLatLng([coords.lat, coords.lng]);
        existingMarker.setIcon(icon);
        existingMarker.setPopupContent(popupContent);
      } else {
        const marker = L.marker([coords.lat, coords.lng], { icon })
          .addTo(map)
          .bindPopup(popupContent);
        marker.on('click', () => setSelectedDriverId(driver.id));
        markersRef.current[driver.id] = marker;
      }
    });

    // Remove markers for drivers that no longer exist or cleared coordinates
    Object.keys(markersRef.current).forEach((id) => {
      if (!activeIds.has(id)) {
        markersRef.current[id].remove();
        delete markersRef.current[id];
      }
    });
  }, [drivers, selectedDriverId, nowMs]);

  const handleSelectDriver = (driver: DriverProfile) => {
    setSelectedUserId(null);
    if (userMarkerRef.current) {
      userMarkerRef.current.remove();
      userMarkerRef.current = null;
    }
    setSelectedDriverId(driver.id);
    const map = mapInstanceRef.current;
    if (!map) return;

    const coords = extractRealDriverCoords(driver);
    if (!coords) return;

    map.flyTo([coords.lat, coords.lng], 14, { duration: 1.0 });

    const marker = markersRef.current[driver.id];
    if (marker) {
      marker.openPopup();
    }
  };

  const handleSelectUser = (user: UserProfile) => {
    setSelectedDriverId(null);
    setSelectedUserId(user.id);
    const map = mapInstanceRef.current;
    if (!map) return;

    const coords = extractRealUserCoords(user);
    if (!coords) {
      if (userMarkerRef.current) {
        userMarkerRef.current.remove();
        userMarkerRef.current = null;
      }
      return;
    }

    const popup = `
      <div style="font-family: inherit; padding: 4px; color: #0f172a; min-width: 190px;">
        <h4 style="margin: 0; font-weight: 700; font-size: 13px;">${user.name || user.fullName || 'User'}</h4>
        <p style="margin: 2px 0 0; font-size: 11px; color: #6d28d9; font-weight: 600;">Role: User</p>
        <p style="margin: 2px 0 0; font-size: 11px; color: #475569;">Phone: ${user.phone || user.phoneNumber || 'N/A'}</p>
        <p style="margin: 2px 0 0; font-size: 10px; color: #64748b;">GPS: ${coords.lat.toFixed(5)}, ${coords.lng.toFixed(5)}</p>
      </div>
    `;

    if (userMarkerRef.current) {
      userMarkerRef.current.setLatLng([coords.lat, coords.lng]);
      userMarkerRef.current.setPopupContent(popup);
    } else {
      userMarkerRef.current = L.marker([coords.lat, coords.lng], {
        icon: buildUserMarkerIcon(),
      })
        .addTo(map)
        .bindPopup(popup);
    }
    map.flyTo([coords.lat, coords.lng], 14, { duration: 1.0 });
    userMarkerRef.current.openPopup();
  };

  // Keep selected User marker synced in real-time
  useEffect(() => {
    if (!selectedUser) return;
    const coords = extractRealUserCoords(selectedUser);
    if (coords && userMarkerRef.current) {
      userMarkerRef.current.setLatLng([coords.lat, coords.lng]);
    }
  }, [selectedUser]);

  const handleFitAllDrivers = () => {
    const map = mapInstanceRef.current;
    if (!map || driversWithLiveGps.length === 0) return;
    const bounds = L.latLngBounds(
      driversWithLiveGps.map((d) => {
        const c = extractRealDriverCoords(d)!;
        return [c.lat, c.lng] as [number, number];
      })
    );
    map.fitBounds(bounds, { padding: [48, 48], maxZoom: 14 });
  };

  return (
    <div className="space-y-6">
      <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-4">
        <div>
          <div className="flex items-center gap-2">
            <MapPin className="w-6 h-6 text-sky-400" />
            <h2 className="text-2xl font-black text-white">Live Fleet Telematics & GPS</h2>
          </div>
          <p className="text-xs text-slate-400 mt-1">
            Real-time GPS positions auto-updating directly from online driver devices every 5 seconds.
          </p>
        </div>

        <div className="flex items-center gap-2">
          {driversWithLiveGps.length > 0 && (
            <button
              onClick={handleFitAllDrivers}
              className="inline-flex items-center gap-1.5 px-3 py-1.5 rounded-xl bg-slate-800 hover:bg-slate-700 border border-slate-700 text-xs font-semibold text-slate-200 transition-colors"
            >
              <Navigation className="w-3.5 h-3.5 text-sky-400" />
              Fit All Active
            </button>
          )}
          <Badge variant="info">
            <span className="w-2 h-2 rounded-full bg-sky-400 animate-ping mr-1.5" />
            {driversWithLiveGps.length} / {drivers.length} Sharing Live GPS
          </Badge>
        </div>
      </div>

      {/* Search Bar for Users & Drivers */}
      <div className="rounded-2xl bg-slate-900/70 border border-slate-800 p-4 space-y-3">
        <div className="relative">
          <Search className="w-4 h-4 text-slate-400 absolute left-3.5 top-1/2 -translate-y-1/2" />
          <input
            type="text"
            value={searchQuery}
            onChange={(e) => setSearchQuery(e.target.value)}
            placeholder="Search Users or Drivers by name..."
            className="w-full pl-10 pr-10 py-2.5 bg-slate-950 border border-slate-700 rounded-xl text-xs text-white placeholder-slate-500 focus:outline-none focus:border-sky-500"
          />
          {searchQuery && (
            <button
              onClick={() => {
                setSearchQuery('');
                setSelectedUserId(null);
                if (userMarkerRef.current) {
                  userMarkerRef.current.remove();
                  userMarkerRef.current = null;
                }
              }}
              className="absolute right-3 top-1/2 -translate-y-1/2 text-slate-400 hover:text-white"
              title="Clear search"
            >
              <X className="w-4 h-4" />
            </button>
          )}
        </div>

        {searchQuery.trim().length > 0 && (
          searchResults.length === 0 ? (
            <p className="text-xs text-slate-400 py-2 text-center">
              No matching users or drivers found
            </p>
          ) : (
            <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-3 gap-2.5 max-h-60 overflow-y-auto pr-1">
              {searchResults.map((item) => {
                const isSelected =
                  (item.role === 'Driver' && selectedDriverId === item.uid) ||
                  (item.role === 'User' && selectedUserId === item.uid);
                return (
                  <button
                    key={`${item.role}_${item.uid}`}
                    type="button"
                    onClick={() => {
                      if (item.role === 'Driver' && 'rawDriver' in item) {
                        handleSelectDriver(item.rawDriver);
                      } else if (item.role === 'User' && 'rawUser' in item) {
                        handleSelectUser(item.rawUser);
                      }
                    }}
                    className={`text-left p-3 rounded-xl border transition-all ${
                      isSelected
                        ? 'bg-sky-500/15 border-sky-500/50 shadow-md'
                        : 'bg-slate-950/70 border-slate-800 hover:border-slate-600'
                    }`}
                  >
                    <div className="flex items-center justify-between gap-2">
                      <span className="text-xs font-bold text-white truncate">{item.name}</span>
                      <Badge variant={item.role === 'Driver' ? 'info' : 'purple'} size="sm">
                        {item.role}
                      </Badge>
                    </div>
                    <div className="mt-1.5 flex items-center justify-between text-[11px] text-slate-400">
                      <span className="flex items-center gap-1 truncate">
                        <Phone className="w-3 h-3 text-slate-500 shrink-0" />
                        {item.phone || 'No phone'}
                      </span>
                      <Badge
                        variant={
                          item.statusLabel === 'Online'
                            ? 'success'
                            : item.statusLabel === 'Offline'
                            ? 'neutral'
                            : 'warning'
                        }
                        size="sm"
                      >
                        {item.statusLabel}
                      </Badge>
                    </div>
                    <div className="mt-1 text-[10px] text-slate-500 flex items-center gap-1">
                      <Clock className="w-2.5 h-2.5" />
                      <span>{formatLastUpdate(item.lastUpdate, nowMs)}</span>
                    </div>
                  </button>
                );
              })}
            </div>
          )
        )}
      </div>

      {/* Selected User Live Telemetry Strip */}
      {selectedUser && (() => {
        const uCoords = extractRealUserCoords(selectedUser);
        return (
          <div className="rounded-2xl bg-slate-900/80 border border-purple-500/30 p-4 flex flex-wrap items-center justify-between gap-4">
            <div className="flex items-center gap-3">
              <div className="p-2.5 rounded-xl bg-purple-500/15 text-purple-400">
                <User className="w-5 h-5" />
              </div>
              <div>
                <div className="flex items-center gap-2">
                  <p className="text-sm font-bold text-white">
                    {selectedUser.name || selectedUser.fullName || 'User'}
                  </p>
                  <Badge variant="purple" size="sm">User</Badge>
                </div>
                <p className="text-xs text-slate-400 mt-0.5">
                  UID: {selectedUser.id} • {selectedUser.phone || selectedUser.phoneNumber || 'No phone'}
                </p>
              </div>
            </div>
            <div className="flex items-center gap-4 text-xs">
              {uCoords ? (
                <span className="font-mono text-emerald-400">
                  GPS: {uCoords.lat.toFixed(5)}, {uCoords.lng.toFixed(5)}
                </span>
              ) : (
                <Badge variant="warning" size="sm">Location Not Available</Badge>
              )}
              <span className="font-mono text-sky-400 flex items-center gap-1">
                <Clock className="w-3.5 h-3.5" />
                {formatLastUpdate((selectedUser as any).lastLocationUpdate || (selectedUser as any).last_location_update || selectedUser.updatedAt, nowMs)}
              </span>
            </div>
          </div>
        );
      })()}

      {/* Selected Driver Live Telemetry Strip */}
      {selectedDriver && (
        <div className="rounded-2xl bg-slate-900/80 border border-sky-500/30 p-4 flex flex-wrap items-center justify-between gap-4">
          <div className="flex items-center gap-3">
            <div className="p-2.5 rounded-xl bg-sky-500/15 text-sky-400">
              <Truck className="w-5 h-5" />
            </div>
            <div>
              <div className="flex items-center gap-2">
                <p className="text-sm font-bold text-white">
                  {selectedDriver.name || selectedDriver.fullName || 'Fleet Driver'}
                </p>
                <Badge variant={selectedDriver.isAvailable ? 'success' : 'neutral'} size="sm">
                  {selectedDriver.isAvailable ? 'Online' : selectedDriver.availabilityStatus === 'on_ride' ? 'On Trip' : 'Offline'}
                </Badge>
                {!extractRealDriverCoords(selectedDriver) && (
                  <Badge variant="warning" size="sm">Location Not Available</Badge>
                )}
              </div>
              <p className="text-xs text-slate-400 mt-0.5">
                {selectedDriver.vehicleType || 'Vehicle'} • {selectedDriver.vehicleNumber || 'No Plate'} • Broker: {selectedDriver.brokerName || 'Unassigned'}
              </p>
            </div>
          </div>

          <div className="flex flex-wrap items-center gap-5 text-xs text-slate-300">
            <div className="flex items-center gap-1.5 max-w-xs">
              <MapPin className="w-3.5 h-3.5 text-emerald-400 shrink-0" />
              <span className="truncate">
                {selectedDriver.currentAddress || selectedDriver.current_address || 'Awaiting reverse geocoded address'}
              </span>
            </div>
            <div className="flex items-center gap-1.5 font-mono text-sky-400">
              <Clock className="w-3.5 h-3.5 shrink-0" />
              <span>
                Updated: {formatLastUpdate(selectedDriver.lastLocationUpdate || selectedDriver.last_location_update || selectedDriver.updatedAt, nowMs)}
              </span>
            </div>
          </div>
        </div>
      )}

      <div className="grid grid-cols-1 lg:grid-cols-4 gap-6 h-[700px]">
        {/* Left Sidebar: Fleet List */}
        <div className="rounded-2xl bg-slate-900/60 border border-slate-800 p-4 backdrop-blur-xl flex flex-col h-full overflow-hidden">
          <div className="flex items-center justify-between pb-3 border-b border-slate-800">
            <h3 className="text-xs font-bold uppercase tracking-wider text-slate-400">
              Fleet Units ({drivers.length})
            </h3>
            <span className="text-[10px] text-sky-400 font-semibold">Auto 5s Sync</span>
          </div>

          <div className="flex-1 overflow-y-auto space-y-2 py-3">
            {drivers.length === 0 ? (
              <div className="py-12 text-center text-xs text-slate-500">
                <Truck className="w-8 h-8 mx-auto mb-2 text-slate-700" />
                No active drivers registered in Firestore
              </div>
            ) : (
              drivers.map((d) => {
                const coords = extractRealDriverCoords(d);
                const addr = (d.currentAddress || d.current_address || '').trim();
                const updatedLabel = formatLastUpdate(
                  d.lastLocationUpdate || d.last_location_update || d.updatedAt,
                  nowMs
                );
                return (
                  <div
                    key={d.id}
                    onClick={() => handleSelectDriver(d)}
                    className={`p-3 rounded-xl border transition-all cursor-pointer ${
                      selectedDriverId === d.id
                        ? 'bg-sky-500/15 border-sky-500/40 shadow-lg'
                        : 'bg-slate-950/60 border-slate-800 hover:border-slate-700'
                    }`}
                  >
                    <div className="flex items-start justify-between gap-2">
                      <div className="min-w-0">
                        <p className="font-semibold text-white text-xs truncate">
                          {d.name || d.fullName || 'Fleet Driver'}
                        </p>
                        <p className="text-[11px] text-slate-400 font-mono mt-0.5 truncate">
                          {d.vehicleType || 'Vehicle'} • {d.vehicleNumber || 'Reg Pending'}
                        </p>
                      </div>
                      <Badge variant={isDriverGenuinelyOnline(d, nowMs) ? 'success' : 'neutral'} size="sm">
                        {isDriverGenuinelyOnline(d, nowMs) ? (d.availabilityStatus === 'on_ride' ? 'On Trip' : 'Online') : 'Offline'}
                      </Badge>
                    </div>

                    {d.brokerName && (
                      <div className="mt-1.5 flex items-center gap-1 text-[10px] text-purple-300 truncate">
                        <Building2 className="w-3 h-3 shrink-0" />
                        <span className="truncate">{d.brokerName}</span>
                      </div>
                    )}

                    {addr && (
                      <p className="mt-1 text-[10px] text-slate-300 line-clamp-1">
                        {addr}
                      </p>
                    )}

                    <div className="mt-2 pt-2 border-t border-slate-800/80 flex items-center justify-between text-[10px] text-slate-400">
                      <span className="flex items-center gap-1">
                        <Phone className="w-3 h-3 text-slate-500" />
                        {d.phone || '—'}
                      </span>
                      {coords ? (
                        <span className="font-mono text-sky-400">
                          {coords.lat.toFixed(4)}, {coords.lng.toFixed(4)}
                        </span>
                      ) : (
                        <span className="text-slate-500">Awaiting GPS</span>
                      )}
                    </div>
                    <div className="mt-1 text-[10px] text-slate-500 flex items-center justify-end gap-1">
                      <Clock className="w-2.5 h-2.5" />
                      <span>{updatedLabel}</span>
                    </div>
                  </div>
                );
              })
            )}
          </div>
        </div>

        {/* Right Area: Interactive Map */}
        <div className="lg:col-span-3 rounded-2xl bg-slate-900 border border-slate-800 overflow-hidden relative shadow-2xl">
          <div ref={mapContainerRef} className="w-full h-full min-h-[500px]" />
        </div>
      </div>
    </div>
  );
};
