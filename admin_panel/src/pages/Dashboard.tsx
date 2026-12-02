import React, { useEffect, useMemo, useState } from 'react';
import {
  Users,
  Briefcase,
  Truck,
  Package,
  CheckCircle2,
  AlertTriangle,
  ArrowRight,
  FileText,
  Clock,
  XCircle,
  Ban,
  Eye,
  X,
  ChevronLeft,
  ChevronRight,
  Navigation
} from 'lucide-react';
import { StatsCard } from '../components/common/StatsCard';
import { Badge } from '../components/common/Badge';
import {
  subscribeUsers,
  subscribeBrokers,
  subscribeDrivers,
  subscribeAllRequests,
  formatPKR
} from '../services/firestoreService';
import { UserProfile, BrokerProfile, DriverProfile, UserRequest } from '../types/models';
import { Link } from 'react-router-dom';
import {
  ResponsiveContainer,
  AreaChart,
  Area,
  XAxis,
  YAxis,
  Tooltip,
  CartesianGrid,
  PieChart,
  Pie,
  Cell,
  Legend
} from 'recharts';

const getRecordTimestampMs = (req: UserRequest): number => {
  const ts = req.createdAt || req.updated_at;
  if (ts?.toMillis) return ts.toMillis();
  if (ts?.seconds) return ts.seconds * 1000;
  if (typeof req.orderId === 'string' && /^\d{12,14}$/.test(req.orderId)) {
    return parseInt(req.orderId, 10);
  }
  if (typeof req.id === 'string' && /^\d{12,14}$/.test(req.id)) {
    return parseInt(req.id, 10);
  }
  if (typeof req.date === 'string' && req.date.trim()) {
    const parsed = new Date(req.date).getTime();
    if (!Number.isNaN(parsed)) return parsed;
  }
  return 0;
};

const formatRecordDate = (req: UserRequest): string => {
  if (req.createdAt?.toDate) {
    return req.createdAt.toDate().toLocaleString('en-PK', {
      day: '2-digit',
      month: 'short',
      year: 'numeric',
      hour: '2-digit',
      minute: '2-digit',
    });
  }
  if (req.date && String(req.date).trim()) return String(req.date);
  const ms = getRecordTimestampMs(req);
  if (ms > 0) {
    return new Date(ms).toLocaleString('en-PK', {
      day: '2-digit',
      month: 'short',
      year: 'numeric',
      hour: '2-digit',
      minute: '2-digit',
    });
  }
  return '—';
};

const getStatusBadgeVariant = (status: string): 'success' | 'info' | 'danger' | 'warning' | 'neutral' => {
  const s = (status || 'pending').toLowerCase();
  if (s === 'completed' || s === 'delivered') return 'success';
  if (['in_transit', 'in-transit', 'heading_to_drop', 'arrived_at_pickup', 'arrived_at_drop', 'started', 'picked_up', 'accepted_by_driver', 'driver_assigned'].includes(s)) {
    return 'info';
  }
  if (s === 'rejected' || s === 'cancelled') return 'danger';
  if (s === 'pending' || s === 'created' || s === 'driver_offer_sent') return 'warning';
  if (s === 'accepted') return 'info';
  return 'neutral';
};

export const Dashboard: React.FC = () => {
  const [users, setUsers] = useState<UserProfile[]>([]);
  const [brokers, setBrokers] = useState<BrokerProfile[]>([]);
  const [drivers, setDrivers] = useState<DriverProfile[]>([]);
  const [requests, setRequests] = useState<UserRequest[]>([]);
  const [loading, setLoading] = useState(true);
  const [selectedOrder, setSelectedOrder] = useState<UserRequest | null>(null);
  const [ordersPage, setOrdersPage] = useState(1);
  const [requestsPage, setRequestsPage] = useState(1);
  const rowsPerPage = 6;

  useEffect(() => {
    const unsubUsers = subscribeUsers((data) => setUsers(data));
    const unsubBrokers = subscribeBrokers((data) => setBrokers(data));
    const unsubDrivers = subscribeDrivers((data) => setDrivers(data));
    const unsubRequests = subscribeAllRequests((data) => {
      setRequests(data);
      setLoading(false);
    });

    return () => {
      unsubUsers();
      unsubBrokers();
      unsubDrivers();
      unsubRequests();
    };
  }, []);

  // Stakeholder counts
  const activeUsersCount = users.filter((u) => u.status !== 'blocked').length;
  const verifiedBrokersCount = brokers.filter((b) => b.isVerified).length;
  const availableDriversCount = drivers.filter((d) => d.isAvailable).length;

  // All sorted requests & orders (newest first)
  const sortedAll = useMemo(
    () => [...requests].sort((a, b) => getRecordTimestampMs(b) - getRecordTimestampMs(a)),
    [requests]
  );

  // Explicit 8-metric breakdown across all requests and orders
  const pendingRequestsList = useMemo(
    () => sortedAll.filter((r) => ['pending', 'created'].includes((r.status || 'pending').toLowerCase())),
    [sortedAll]
  );
  const acceptedOrdersList = useMemo(
    () => sortedAll.filter((r) => ['accepted', 'driver_offer_sent', 'driver_assigned', 'accepted_by_driver'].includes((r.status || '').toLowerCase())),
    [sortedAll]
  );
  const inTransitOrdersList = useMemo(
    () => sortedAll.filter((r) => ['in_transit', 'in-transit', 'heading_to_drop', 'arrived_at_pickup', 'arrived_at_drop', 'started', 'picked_up'].includes((r.status || '').toLowerCase())),
    [sortedAll]
  );
  const completedOrdersList = useMemo(
    () => sortedAll.filter((r) => ['completed', 'delivered'].includes((r.status || '').toLowerCase())),
    [sortedAll]
  );
  const rejectedOrdersList = useMemo(
    () => sortedAll.filter((r) => (r.status || '').toLowerCase() === 'rejected'),
    [sortedAll]
  );
  const cancelledOrdersList = useMemo(
    () => sortedAll.filter((r) => (r.status || '').toLowerCase() === 'cancelled'),
    [sortedAll]
  );

  // Orders are records in Orders collection or progressed past initial request state
  const allOrdersList = useMemo(
    () =>
      sortedAll.filter((r) => {
        const s = (r.status || '').toLowerCase();
        const inOrdersCol = (r.sourceCollection || '').includes('Orders');
        return inOrdersCol || (s !== 'pending' && s !== 'created');
      }),
    [sortedAll]
  );

  const recentOrdersTotalPages = Math.max(1, Math.ceil(allOrdersList.length / rowsPerPage));
  const paginatedRecentOrders = allOrdersList.slice(
    (ordersPage - 1) * rowsPerPage,
    ordersPage * rowsPerPage
  );

  const recentRequestsTotalPages = Math.max(1, Math.ceil(sortedAll.length / rowsPerPage));
  const paginatedRecentRequests = sortedAll.slice(
    (requestsPage - 1) * rowsPerPage,
    requestsPage * rowsPerPage
  );

  // Total finalized deal volume (GMV)
  const totalGMV = requests.reduce((sum, r) => {
    const fare = r.finalFare || r.acceptedFare || r.customerFare || 0;
    return sum + (typeof fare === 'number' ? fare : 0);
  }, 0);

  const orderStatusPieData = [
    { name: 'Completed', value: completedOrdersList.length, color: '#10b981' },
    { name: 'In Transit', value: inTransitOrdersList.length, color: '#0284c7' },
    { name: 'Accepted', value: acceptedOrdersList.length, color: '#8b5cf6' },
    { name: 'Pending Requests', value: pendingRequestsList.length, color: '#f59e0b' },
    { name: 'Rejected / Cancelled', value: rejectedOrdersList.length + cancelledOrdersList.length, color: '#f43f5e' },
  ].filter((item) => item.value > 0);

  const displayPieData =
    orderStatusPieData.length > 0
      ? orderStatusPieData
      : [
          { name: 'Drivers', value: drivers.length || 1, color: '#0284c7' },
          { name: 'Brokers', value: brokers.length || 1, color: '#8b5cf6' },
          { name: 'Users', value: users.length || 1, color: '#10b981' },
        ];

  const daysOfWeek = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];
  const dayBuckets: Record<string, { loads: number; completed: number }> = {
    Mon: { loads: 0, completed: 0 },
    Tue: { loads: 0, completed: 0 },
    Wed: { loads: 0, completed: 0 },
    Thu: { loads: 0, completed: 0 },
    Fri: { loads: 0, completed: 0 },
    Sat: { loads: 0, completed: 0 },
    Sun: { loads: 0, completed: 0 },
  };

  requests.forEach((r) => {
    const ms = getRecordTimestampMs(r);
    if (ms > 0) {
      const d = new Date(ms);
      const dayName = daysOfWeek[d.getDay()];
      if (dayBuckets[dayName]) {
        dayBuckets[dayName].loads++;
        if (r.status === 'completed' || r.status === 'delivered') {
          dayBuckets[dayName].completed++;
        }
      }
    }
  });

  const trendData = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'].map((day) => ({
    day,
    loads: dayBuckets[day].loads,
    completed: dayBuckets[day].completed,
  }));

  return (
    <div className="space-y-8">
      {/* Welcome Banner */}
      <div className="relative overflow-hidden rounded-3xl bg-gradient-to-r from-brand-900/60 via-slate-900 to-purple-950/40 p-6 sm:p-8 border border-slate-800 shadow-2xl backdrop-blur-xl">
        <div className="relative z-10 max-w-2xl">
          <div className="inline-flex items-center gap-2 px-3 py-1 rounded-full bg-brand-500/10 border border-brand-500/20 text-brand-300 text-xs font-semibold mb-3">
            <span className="w-2 h-2 rounded-full bg-brand-400" />
            Live Cloud Data Stream
          </div>
          <h2 className="text-2xl sm:text-3xl font-black text-white tracking-tight">
            TruckLink AI Command Center
          </h2>
          <p className="mt-2 text-sm text-slate-300">
            Real-time telemetry, aggregated requests & orders visibility, and ecosystem oversight across Users, Brokers, and Drivers.
          </p>
        </div>
      </div>

      {/* Primary Stakeholder & Volume Metrics */}
      <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-4 gap-5">
        <StatsCard
          title="Registered Users"
          value={loading ? '...' : users.length}
          subtitle={`${activeUsersCount} active accounts`}
          icon={Users}
          color="blue"
        />
        <StatsCard
          title="Registered Brokers"
          value={loading ? '...' : brokers.length}
          subtitle={`${verifiedBrokersCount} verified partners`}
          icon={Briefcase}
          color="purple"
        />
        <StatsCard
          title="Active Drivers"
          value={loading ? '...' : drivers.length}
          subtitle={`${availableDriversCount} currently available`}
          icon={Truck}
          color="cyan"
        />
        <StatsCard
          title="Total Requests"
          value={loading ? '...' : requests.length}
          subtitle={`${allOrdersList.length} tracked orders`}
          icon={Package}
          color="emerald"
        />
      </div>

      {/* Explicit Request & Order Status Metrics */}
      <div className="grid grid-cols-2 sm:grid-cols-4 lg:grid-cols-8 gap-3">
        {[
          { label: 'Total Requests', val: requests.length, icon: FileText, tone: 'text-sky-400 bg-sky-500/10 border-sky-500/20' },
          { label: 'Total Orders', val: allOrdersList.length, icon: Package, tone: 'text-indigo-400 bg-indigo-500/10 border-indigo-500/20' },
          { label: 'Pending Requests', val: pendingRequestsList.length, icon: Clock, tone: 'text-amber-400 bg-amber-500/10 border-amber-500/20' },
          { label: 'Accepted Orders', val: acceptedOrdersList.length, icon: CheckCircle2, tone: 'text-purple-400 bg-purple-500/10 border-purple-500/20' },
          { label: 'In Transit Orders', val: inTransitOrdersList.length, icon: Navigation, tone: 'text-cyan-400 bg-cyan-500/10 border-cyan-500/20' },
          { label: 'Completed Orders', val: completedOrdersList.length, icon: CheckCircle2, tone: 'text-emerald-400 bg-emerald-500/10 border-emerald-500/20' },
          { label: 'Rejected Orders', val: rejectedOrdersList.length, icon: XCircle, tone: 'text-rose-400 bg-rose-500/10 border-rose-500/20' },
          { label: 'Cancelled Orders', val: cancelledOrdersList.length, icon: Ban, tone: 'text-slate-300 bg-slate-500/10 border-slate-500/20' },
        ].map((card) => {
          const IconComp = card.icon;
          return (
            <div
              key={card.label}
              className="rounded-2xl bg-slate-900/70 border border-slate-800 p-3.5 flex flex-col justify-between"
            >
              <div className={`w-7 h-7 rounded-lg border flex items-center justify-center mb-2 ${card.tone}`}>
                <IconComp className="w-3.5 h-3.5" />
              </div>
              <div className="text-xl font-black text-white">
                {loading ? '—' : card.val}
              </div>
              <div className="text-[11px] font-medium text-slate-400 mt-0.5">
                {card.label}
              </div>
            </div>
          );
        })}
      </div>

      {/* Analytics Charts Row */}
      <div className="grid grid-cols-1 lg:grid-cols-3 gap-6">
        <div className="lg:col-span-2 rounded-2xl bg-slate-900/60 border border-slate-800 p-6 backdrop-blur-xl shadow-xl">
          <div className="flex items-center justify-between mb-6">
            <div>
              <h3 className="text-base font-bold text-white">Logistics & Load Traffic</h3>
              <p className="text-xs text-slate-400">Total freight volume across weekly timeline</p>
            </div>
            <div className="flex items-center gap-2">
              <span className="text-xs font-semibold text-emerald-400 bg-emerald-500/10 px-2.5 py-1 rounded-lg border border-emerald-500/20">
                GMV: {formatPKR(totalGMV)}
              </span>
            </div>
          </div>

          <div className="h-64 w-full">
            <ResponsiveContainer width="100%" height="100%">
              <AreaChart data={trendData}>
                <defs>
                  <linearGradient id="loadGrad" x1="0" y1="0" x2="0" y2="1">
                    <stop offset="5%" stopColor="#0284c7" stopOpacity={0.4} />
                    <stop offset="95%" stopColor="#0284c7" stopOpacity={0.0} />
                  </linearGradient>
                  <linearGradient id="compGrad" x1="0" y1="0" x2="0" y2="1">
                    <stop offset="5%" stopColor="#10b981" stopOpacity={0.4} />
                    <stop offset="95%" stopColor="#10b981" stopOpacity={0.0} />
                  </linearGradient>
                </defs>
                <CartesianGrid strokeDasharray="3 3" stroke="#1e293b" />
                <XAxis dataKey="day" stroke="#64748b" textAnchor="end" fontSize={12} />
                <YAxis stroke="#64748b" fontSize={12} allowDecimals={false} />
                <Tooltip
                  contentStyle={{
                    backgroundColor: '#0f172a',
                    borderColor: '#334155',
                    borderRadius: '0.75rem',
                    color: '#f8fafc',
                  }}
                />
                <Area
                  type="monotone"
                  dataKey="loads"
                  stroke="#0284c7"
                  strokeWidth={2}
                  fillOpacity={1}
                  fill="url(#loadGrad)"
                  name="Loads Placed"
                />
                <Area
                  type="monotone"
                  dataKey="completed"
                  stroke="#10b981"
                  strokeWidth={2}
                  fillOpacity={1}
                  fill="url(#compGrad)"
                  name="Completed"
                />
              </AreaChart>
            </ResponsiveContainer>
          </div>
        </div>

        <div className="rounded-2xl bg-slate-900/60 border border-slate-800 p-6 backdrop-blur-xl shadow-xl flex flex-col justify-between">
          <div>
            <h3 className="text-base font-bold text-white">System Distribution</h3>
            <p className="text-xs text-slate-400">Order statuses & platform composition</p>
          </div>

          <div className="h-56 w-full my-2">
            <ResponsiveContainer width="100%" height="100%">
              <PieChart>
                <Pie
                  data={displayPieData}
                  cx="50%"
                  cy="50%"
                  innerRadius={50}
                  outerRadius={75}
                  paddingAngle={5}
                  dataKey="value"
                >
                  {displayPieData.map((entry, index) => (
                    <Cell key={`cell-${index}`} fill={entry.color} />
                  ))}
                </Pie>
                <Tooltip
                  contentStyle={{
                    backgroundColor: '#0f172a',
                    borderColor: '#334155',
                    borderRadius: '0.75rem',
                    color: '#f8fafc',
                  }}
                />
                <Legend
                  verticalAlign="bottom"
                  height={36}
                  formatter={(value) => <span className="text-xs text-slate-300">{value}</span>}
                />
              </PieChart>
            </ResponsiveContainer>
          </div>

          <div className="pt-3 border-t border-slate-800/80 flex items-center justify-between text-xs text-slate-400">
            <span>Multi-collection real-time sync</span>
            <span className="text-emerald-400 font-semibold">{requests.length} Records</span>
          </div>
        </div>
      </div>

      {/* Recent Orders Table (All Required Columns + View Details + Pagination) */}
      <div className="rounded-2xl bg-slate-900/60 border border-slate-800 p-6 backdrop-blur-xl shadow-xl">
        <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-2 mb-4">
          <div className="flex items-center gap-2">
            <Package className="w-5 h-5 text-sky-400" />
            <h3 className="text-base font-bold text-white">Recent Orders ({allOrdersList.length})</h3>
          </div>
          <Link
            to="/requests"
            className="inline-flex items-center gap-1 text-xs font-semibold text-sky-400 hover:text-sky-300"
          >
            Open Full Requests & Orders Manager <ArrowRight className="w-3.5 h-3.5" />
          </Link>
        </div>

        {paginatedRecentOrders.length === 0 ? (
          <div className="py-10 text-center text-slate-400">
            <Package className="w-8 h-8 text-slate-600 mx-auto mb-2" />
            <p className="text-sm font-medium text-slate-300">No orders recorded in Firestore yet</p>
          </div>
        ) : (
          <>
            <div className="overflow-x-auto">
              <table className="w-full text-left text-xs text-slate-300 whitespace-nowrap">
                <thead className="text-slate-500 uppercase tracking-wider border-b border-slate-800">
                  <tr>
                    <th className="py-3 px-3">Order ID</th>
                    <th className="py-3 px-3">Request ID</th>
                    <th className="py-3 px-3">Customer</th>
                    <th className="py-3 px-3">Broker</th>
                    <th className="py-3 px-3">Assigned Driver</th>
                    <th className="py-3 px-3">Pickup City</th>
                    <th className="py-3 px-3">Drop-off City</th>
                    <th className="py-3 px-3">Vehicle Type</th>
                    <th className="py-3 px-3">Amount</th>
                    <th className="py-3 px-3">Status</th>
                    <th className="py-3 px-3">Created</th>
                    <th className="py-3 px-3 text-right">Action</th>
                  </tr>
                </thead>
                <tbody className="divide-y divide-slate-800/60">
                  {paginatedRecentOrders.map((req) => (
                    <tr key={req.id} className="hover:bg-slate-800/30 transition-colors">
                      <td className="py-3 px-3 font-mono text-sky-400 font-semibold">
                        <div>#{req.numericOrderNo || req.orderNo || req.id.substring(0, 8)}</div>
                        <div className="text-[10px] text-slate-500">{req.orderId || req.id}</div>
                      </td>
                      <td className="py-3 px-3 font-mono text-slate-300">
                        {req.requestId || req.id}
                      </td>
                      <td className="py-3 px-3">
                        <div className="font-medium text-white">{req.userName || 'Verified Shipper'}</div>
                        <div className="text-[10px] font-mono text-slate-500">{req.userUid || '—'}</div>
                      </td>
                      <td className="py-3 px-3">
                        <div className="font-medium text-purple-300">{req.brokerName || 'Unassigned'}</div>
                        <div className="text-[10px] font-mono text-slate-500">{req.brokerId || '—'}</div>
                      </td>
                      <td className="py-3 px-3">
                        <div className="font-medium text-cyan-300">{req.driverName || 'Unassigned'}</div>
                        <div className="text-[10px] font-mono text-slate-500">{req.driverId || '—'}</div>
                      </td>
                      <td className="py-3 px-3">{req.pickupCity || req.pickupLocation || '—'}</td>
                      <td className="py-3 px-3">{req.dropCity || req.dropoffLocation || '—'}</td>
                      <td className="py-3 px-3">{req.vehicleType || req.driverVehicleType || '—'}</td>
                      <td className="py-3 px-3 font-semibold text-emerald-400">
                        {req.finalFare
                          ? formatPKR(req.finalFare)
                          : req.customerFare
                          ? formatPKR(req.customerFare)
                          : '—'}
                      </td>
                      <td className="py-3 px-3">
                        <Badge variant={getStatusBadgeVariant(req.status || 'pending')} size="sm">
                          {req.status || 'pending'}
                        </Badge>
                      </td>
                      <td className="py-3 px-3 text-slate-400">{formatRecordDate(req)}</td>
                      <td className="py-3 px-3 text-right">
                        <button
                          onClick={() => setSelectedOrder(req)}
                          className="inline-flex items-center gap-1 px-2.5 py-1.5 rounded-lg bg-slate-800 hover:bg-slate-700 text-sky-300 font-semibold transition-colors"
                        >
                          <Eye className="w-3.5 h-3.5" /> View Details
                        </button>
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>

            {recentOrdersTotalPages > 1 && (
              <div className="mt-4 pt-3 border-t border-slate-800 flex items-center justify-between text-xs text-slate-400">
                <span>
                  Page {ordersPage} of {recentOrdersTotalPages} ({allOrdersList.length} total orders)
                </span>
                <div className="flex items-center gap-1.5">
                  <button
                    disabled={ordersPage <= 1}
                    onClick={() => setOrdersPage((p) => Math.max(1, p - 1))}
                    className="p-1.5 rounded-lg bg-slate-800 disabled:opacity-40 hover:bg-slate-700 text-white"
                  >
                    <ChevronLeft className="w-4 h-4" />
                  </button>
                  <button
                    disabled={ordersPage >= recentOrdersTotalPages}
                    onClick={() => setOrdersPage((p) => Math.min(recentOrdersTotalPages, p + 1))}
                    className="p-1.5 rounded-lg bg-slate-800 disabled:opacity-40 hover:bg-slate-700 text-white"
                  >
                    <ChevronRight className="w-4 h-4" />
                  </button>
                </div>
              </div>
            )}
          </>
        )}
      </div>

      {/* Recent Requests & Shortcuts Row */}
      <div className="grid grid-cols-1 lg:grid-cols-3 gap-6">
        <div className="lg:col-span-2 rounded-2xl bg-slate-900/60 border border-slate-800 p-6 backdrop-blur-xl shadow-xl">
          <div className="flex items-center justify-between mb-4">
            <div className="flex items-center gap-2">
              <FileText className="w-5 h-5 text-amber-400" />
              <h3 className="text-base font-bold text-white">Recent Requests ({sortedAll.length})</h3>
            </div>
            <Link
              to="/requests"
              className="inline-flex items-center gap-1 text-xs font-semibold text-sky-400 hover:text-sky-300"
            >
              View All Requests <ArrowRight className="w-3.5 h-3.5" />
            </Link>
          </div>

          {paginatedRecentRequests.length === 0 ? (
            <div className="py-8 text-center text-slate-400 text-xs">No shipment requests recorded yet.</div>
          ) : (
            <>
              <div className="overflow-x-auto">
                <table className="w-full text-left text-xs text-slate-300 whitespace-nowrap">
                  <thead className="text-slate-500 uppercase tracking-wider border-b border-slate-800">
                    <tr>
                      <th className="py-2.5 px-3">Request ID</th>
                      <th className="py-2.5 px-3">Shipper</th>
                      <th className="py-2.5 px-3">Route</th>
                      <th className="py-2.5 px-3">Vehicle</th>
                      <th className="py-2.5 px-3">Status</th>
                      <th className="py-2.5 px-3 text-right">Details</th>
                    </tr>
                  </thead>
                  <tbody className="divide-y divide-slate-800/60">
                    {paginatedRecentRequests.map((req) => (
                      <tr key={req.id} className="hover:bg-slate-800/30 transition-colors">
                        <td className="py-2.5 px-3 font-mono text-amber-300 font-semibold">
                          #{req.numericOrderNo || req.orderNo || req.id.substring(0, 8)}
                        </td>
                        <td className="py-2.5 px-3 text-white font-medium">{req.userName || 'Verified User'}</td>
                        <td className="py-2.5 px-3">
                          {req.pickupCity || '—'} → {req.dropCity || '—'}
                        </td>
                        <td className="py-2.5 px-3">{req.vehicleType || '—'}</td>
                        <td className="py-2.5 px-3">
                          <Badge variant={getStatusBadgeVariant(req.status || 'pending')} size="sm">
                            {req.status || 'pending'}
                          </Badge>
                        </td>
                        <td className="py-2.5 px-3 text-right">
                          <button
                            onClick={() => setSelectedOrder(req)}
                            className="text-sky-400 hover:text-sky-300 font-semibold"
                          >
                            View
                          </button>
                        </td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>

              {recentRequestsTotalPages > 1 && (
                <div className="mt-4 pt-3 border-t border-slate-800 flex items-center justify-between text-xs text-slate-400">
                  <span>Page {requestsPage} of {recentRequestsTotalPages}</span>
                  <div className="flex items-center gap-1.5">
                    <button
                      disabled={requestsPage <= 1}
                      onClick={() => setRequestsPage((p) => Math.max(1, p - 1))}
                      className="p-1.5 rounded-lg bg-slate-800 disabled:opacity-40 hover:bg-slate-700 text-white"
                    >
                      <ChevronLeft className="w-4 h-4" />
                    </button>
                    <button
                      disabled={requestsPage >= recentRequestsTotalPages}
                      onClick={() => setRequestsPage((p) => Math.min(recentRequestsTotalPages, p + 1))}
                      className="p-1.5 rounded-lg bg-slate-800 disabled:opacity-40 hover:bg-slate-700 text-white"
                    >
                      <ChevronRight className="w-4 h-4" />
                    </button>
                  </div>
                </div>
              )}
            </>
          )}
        </div>

        {/* Administrative Shortcuts */}
        <div className="rounded-2xl bg-slate-900/60 border border-slate-800 p-6 backdrop-blur-xl shadow-xl flex flex-col justify-between space-y-4">
          <div>
            <h3 className="text-base font-bold text-white mb-1">Administrative Shortcuts</h3>
            <p className="text-xs text-slate-400 mb-4">Direct dispatch & operational controls</p>

            <div className="space-y-2.5">
              <Link
                to="/tracking"
                className="flex items-center justify-between p-3 rounded-xl bg-slate-800/50 hover:bg-slate-800 border border-slate-700/60 transition-colors group"
              >
                <div className="flex items-center gap-3">
                  <div className="p-2 rounded-lg bg-sky-500/10 text-sky-400">
                    <Truck className="w-4 h-4" />
                  </div>
                  <div>
                    <p className="text-xs font-semibold text-white">Live Telematics Map</p>
                    <p className="text-[11px] text-slate-400">Monitor active trucks on GPS</p>
                  </div>
                </div>
                <ArrowRight className="w-4 h-4 text-slate-400 group-hover:text-white transition-colors" />
              </Link>

              <Link
                to="/requests"
                className="flex items-center justify-between p-3 rounded-xl bg-slate-800/50 hover:bg-slate-800 border border-slate-700/60 transition-colors group"
              >
                <div className="flex items-center gap-3">
                  <div className="p-2 rounded-lg bg-purple-500/10 text-purple-400">
                    <FileText className="w-4 h-4" />
                  </div>
                  <div>
                    <p className="text-xs font-semibold text-white">Requests & Orders</p>
                    <p className="text-[11px] text-slate-400">Complete lifecycle, fares & stakeholder assignees</p>
                  </div>
                </div>
                <ArrowRight className="w-4 h-4 text-slate-400 group-hover:text-white transition-colors" />
              </Link>

              <Link
                to="/notifications"
                className="flex items-center justify-between p-3 rounded-xl bg-slate-800/50 hover:bg-slate-800 border border-slate-700/60 transition-colors group"
              >
                <div className="flex items-center gap-3">
                  <div className="p-2 rounded-lg bg-amber-500/10 text-amber-400">
                    <AlertTriangle className="w-4 h-4" />
                  </div>
                  <div>
                    <p className="text-xs font-semibold text-white">Broadcast Alerts & FCM Push</p>
                    <p className="text-[11px] text-slate-400">Send instant announcement to mobile apps</p>
                  </div>
                </div>
                <ArrowRight className="w-4 h-4 text-slate-400 group-hover:text-white transition-colors" />
              </Link>
            </div>
          </div>

          <div className="p-3.5 rounded-xl bg-emerald-500/10 border border-emerald-500/20 text-xs text-emerald-300 flex items-center gap-2">
            <CheckCircle2 className="w-4 h-4 text-emerald-400 shrink-0" />
            <span>All system nodes & Firestore streams operating normally.</span>
          </div>
        </div>
      </div>

      {/* View Order/Request Details Modal */}
      {selectedOrder && (
        <div className="fixed inset-0 z-50 bg-slate-950/75 backdrop-blur-sm flex items-center justify-center p-4">
          <div className="w-full max-w-2xl rounded-2xl bg-slate-900 border border-slate-700 shadow-2xl overflow-hidden">
            <div className="flex items-center justify-between px-6 py-4 border-b border-slate-800">
              <div>
                <h3 className="text-lg font-bold text-white">
                  Order #{selectedOrder.numericOrderNo || selectedOrder.orderNo || selectedOrder.id}
                </h3>
                <p className="text-xs font-mono text-slate-400">
                  Order ID: {selectedOrder.orderId || selectedOrder.id} • Request ID: {selectedOrder.requestId || selectedOrder.id}
                </p>
              </div>
              <button
                onClick={() => setSelectedOrder(null)}
                className="p-1.5 rounded-lg hover:bg-slate-800 text-slate-400 hover:text-white"
              >
                <X className="w-5 h-5" />
              </button>
            </div>

            <div className="p-6 space-y-4 text-xs max-h-[75vh] overflow-y-auto">
              <div className="flex items-center justify-between">
                <Badge variant={getStatusBadgeVariant(selectedOrder.status || 'pending')}>
                  {selectedOrder.status || 'pending'}
                </Badge>
                <span className="text-slate-400">Created: {formatRecordDate(selectedOrder)}</span>
              </div>

              <div className="grid grid-cols-1 sm:grid-cols-3 gap-3">
                <div className="p-3 rounded-xl bg-slate-950/70 border border-slate-800">
                  <p className="text-[10px] uppercase text-slate-500 font-bold">Customer</p>
                  <p className="font-semibold text-white mt-1">{selectedOrder.userName || 'Verified Shipper'}</p>
                  <p className="font-mono text-[10px] text-slate-400 truncate">{selectedOrder.userUid || '—'}</p>
                </div>
                <div className="p-3 rounded-xl bg-slate-950/70 border border-slate-800">
                  <p className="text-[10px] uppercase text-slate-500 font-bold">Broker</p>
                  <p className="font-semibold text-purple-300 mt-1">{selectedOrder.brokerName || 'Unassigned'}</p>
                  <p className="font-mono text-[10px] text-slate-400 truncate">{selectedOrder.brokerId || '—'}</p>
                </div>
                <div className="p-3 rounded-xl bg-slate-950/70 border border-slate-800">
                  <p className="text-[10px] uppercase text-slate-500 font-bold">Assigned Driver</p>
                  <p className="font-semibold text-cyan-300 mt-1">{selectedOrder.driverName || 'Unassigned'}</p>
                  <p className="font-mono text-[10px] text-slate-400 truncate">{selectedOrder.driverId || '—'}</p>
                </div>
              </div>

              <div className="grid grid-cols-2 sm:grid-cols-4 gap-3">
                <div className="p-3 rounded-xl bg-slate-950/70 border border-slate-800">
                  <p className="text-[10px] text-slate-500">Pickup City</p>
                  <p className="font-semibold text-white mt-0.5">{selectedOrder.pickupCity || '—'}</p>
                </div>
                <div className="p-3 rounded-xl bg-slate-950/70 border border-slate-800">
                  <p className="text-[10px] text-slate-500">Drop-off City</p>
                  <p className="font-semibold text-white mt-0.5">{selectedOrder.dropCity || '—'}</p>
                </div>
                <div className="p-3 rounded-xl bg-slate-950/70 border border-slate-800">
                  <p className="text-[10px] text-slate-500">Vehicle Type</p>
                  <p className="font-semibold text-white mt-0.5">{selectedOrder.vehicleType || '—'}</p>
                </div>
                <div className="p-3 rounded-xl bg-slate-950/70 border border-slate-800">
                  <p className="text-[10px] text-slate-500">Order Amount</p>
                  <p className="font-semibold text-emerald-400 mt-0.5">
                    {selectedOrder.finalFare
                      ? formatPKR(selectedOrder.finalFare)
                      : selectedOrder.customerFare
                      ? formatPKR(selectedOrder.customerFare)
                      : '—'}
                  </p>
                </div>
              </div>

              <div className="p-3 rounded-xl bg-slate-950/70 border border-slate-800 space-y-1">
                <p className="text-[10px] uppercase text-slate-500 font-bold">Cargo & Route Details</p>
                <p className="text-slate-200">
                  Item: {selectedOrder.itemType || 'General Freight'} • Weight: {selectedOrder.weight ?? '—'} • Qty: {selectedOrder.quantity ?? '—'}
                </p>
                <p className="text-slate-400">From: {selectedOrder.pickupLocation || '—'}</p>
                <p className="text-slate-400">To: {selectedOrder.dropoffLocation || '—'}</p>
                {selectedOrder.sourceCollection && (
                  <p className="text-[10px] text-slate-500 pt-1">Sources: {selectedOrder.sourceCollection}</p>
                )}
              </div>

              <div className="flex justify-end gap-2 pt-2">
                <Link
                  to="/requests"
                  onClick={() => setSelectedOrder(null)}
                  className="px-4 py-2 rounded-xl bg-sky-600 hover:bg-sky-500 text-white font-semibold"
                >
                  Open in Requests Manager
                </Link>
                <button
                  onClick={() => setSelectedOrder(null)}
                  className="px-4 py-2 rounded-xl bg-slate-800 hover:bg-slate-700 text-slate-200 font-semibold"
                >
                  Close
                </button>
              </div>
            </div>
          </div>
        </div>
      )}
    </div>
  );
};
