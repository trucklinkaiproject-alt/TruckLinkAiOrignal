import React, { useEffect, useMemo, useState } from 'react';
import { DataTable, Column } from '../components/common/DataTable';
import { Badge } from '../components/common/Badge';
import { Modal } from '../components/common/Modal';
import {
  subscribeBrokers,
  subscribeDrivers,
  subscribeOrders,
  updateBrokerStatus,
  verifyBroker,
  deleteBrokerDoc,
} from '../services/firestoreService';
import { adminApiService } from '../services/adminApiService';
import { BrokerProfile, DriverProfile, OrderItem } from '../types/models';
import { evaluateAdminDriverStatus } from '../utils/driverStatus';
import { useAuth } from '../context/AuthContext';
import {
  Briefcase,
  CheckCircle2,
  Ban,
  Trash2,
  Eye,
  Star,
  Building,
  Phone,
  Mail,
  MapPin,
  ShieldCheck,
  Plus,
  Pencil,
  KeyRound,
  Copy,
  Check,
  Users,
  Truck,
  AlertTriangle,
  PackageCheck,
} from 'lucide-react';
import { CsvExportButton } from '../components/common/CsvExportButton';

export const Brokers: React.FC = () => {
  const [brokers, setBrokers] = useState<BrokerProfile[]>([]);
  const [drivers, setDrivers] = useState<DriverProfile[]>([]);
  const [orders, setOrders] = useState<OrderItem[]>([]);
  const [loading, setLoading] = useState(true);

  const [selectedBroker, setSelectedBroker] = useState<BrokerProfile | null>(null);
  const [isDetailOpen, setIsDetailOpen] = useState(false);
  const [isCreateOpen, setIsCreateOpen] = useState(false);
  const [isEditOpen, setIsEditOpen] = useState(false);
  const [isResetPwdOpen, setIsResetPwdOpen] = useState(false);
  const [isDeleteModalOpen, setIsDeleteModalOpen] = useState(false);
  const [forceDelete, setForceDelete] = useState(false);

  const [actionLoading, setActionLoading] = useState(false);
  const [errorMsg, setErrorMsg] = useState<string | null>(null);
  const [bannerMsg, setBannerMsg] = useState<string | null>(null);

  // Auth status metadata for inspected broker
  const [inspectedAuthStatus, setInspectedAuthStatus] = useState<{
    emailVerified?: boolean | null;
    disabled?: boolean | null;
  } | null>(null);

  // Create form state
  const [createCompanyName, setCreateCompanyName] = useState('');
  const [createName, setCreateName] = useState('');
  const [createEmail, setCreateEmail] = useState('');
  const [createPhone, setCreatePhone] = useState('');
  const [createCity, setCreateCity] = useState('');
  const [createAddress, setCreateAddress] = useState('');
  const [createPassword, setCreatePassword] = useState('');
  const [generatePassword, setGeneratePassword] = useState(true);
  const [autoVerifyEmail, setAutoVerifyEmail] = useState(true);
  const [createIsVerified, setCreateIsVerified] = useState(true);

  // Credentials modal state (one-time secure display)
  const [createdCredentials, setCreatedCredentials] = useState<{
    title: string;
    uid: string;
    email: string;
    password?: string | null;
    resetLink?: string | null;
    emailVerified?: boolean;
  } | null>(null);
  const [copiedField, setCopiedField] = useState<string | null>(null);

  // Edit form state
  const [editCompanyName, setEditCompanyName] = useState('');
  const [editName, setEditName] = useState('');
  const [editPhone, setEditPhone] = useState('');
  const [editCity, setEditCity] = useState('');
  const [editAddress, setEditAddress] = useState('');
  const [editIsVerified, setEditIsVerified] = useState(true);
  const [editStatus, setEditStatus] = useState<'online' | 'offline' | 'blocked'>('online');

  // Reset password form state
  const [resetNewPwd, setResetNewPwd] = useState('');
  const [resetGeneratePwd, setResetGeneratePwd] = useState(true);

  const { adminProfile, currentUser } = useAuth();
  const adminEmail = currentUser?.email || adminProfile?.email || 'admin@trucklink.ai';
  const adminId = currentUser?.uid || adminProfile?.uid || 'admin';

  useEffect(() => {
    const unsubBrokers = subscribeBrokers((data) => {
      setBrokers(data);
      setLoading(false);
    });
    const unsubDrivers = subscribeDrivers((data) => setDrivers(data));
    const unsubOrders = subscribeOrders((data) => setOrders(data));
    return () => {
      unsubBrokers();
      unsubDrivers();
      unsubOrders();
    };
  }, []);

  // Derive live per-broker stats (assigned drivers, active drivers, vehicle types, completed/active orders)
  const brokerStatsMap = useMemo(() => {
    const map = new Map<
      string,
      {
        assignedDrivers: DriverProfile[];
        activeDrivers: DriverProfile[];
        availableDrivers: DriverProfile[];
        vehicleTypes: string[];
        completedOrders: number;
        activeOrders: number;
      }
    >();

    brokers.forEach((b) => {
      const assigned = drivers.filter(
        (d) => (d.brokerId || d.broker_id || '') === b.id
      );
      const active = assigned.filter((d) => {
        const evalStatus = evaluateAdminDriverStatus(d);
        const st = String(d.status || 'active').toLowerCase();
        return evalStatus.isEmailVerified && evalStatus.isNetworkActive && st !== 'blocked' && st !== 'suspended' && st !== 'inactive';
      });
      const available = active.filter((d) => evaluateAdminDriverStatus(d).isAvailable);
      const vTypes = Array.from(
        new Set(
          active
            .map((d) => (d.vehicleType || d.vehicle_type || '').trim())
            .filter(Boolean)
        )
      );

      const brokerOrders = orders.filter(
        (o: any) => (o.brokerId || o.broker_id || '') === b.id
      );
      const completedFromOrders = brokerOrders.filter(
        (o) => String(o.status || '').toLowerCase() === 'completed'
      ).length;
      const activeOrdersCount = brokerOrders.filter((o) => {
        const s = String(o.status || '').toLowerCase();
        return s !== 'completed' && s !== 'cancelled' && s !== 'rejected' && s !== 'declined';
      }).length;

      const completedCount = Math.max(
        completedFromOrders,
        Number(b.completed_requests || 0)
      );

      map.set(b.id, {
        assignedDrivers: assigned,
        activeDrivers: active,
        availableDrivers: available,
        vehicleTypes: vTypes,
        completedOrders: completedCount,
        activeOrders: activeOrdersCount,
      });
    });

    return map;
  }, [brokers, drivers, orders]);

  const copyToClipboard = (label: string, text: string) => {
    navigator.clipboard.writeText(text);
    setCopiedField(label);
    window.setTimeout(() => setCopiedField(null), 2000);
  };

  const showToast = (msg: string) => {
    setBannerMsg(msg);
    window.setTimeout(() => setBannerMsg(null), 5000);
  };

  const resetCreateForm = () => {
    setCreateCompanyName('');
    setCreateName('');
    setCreateEmail('');
    setCreatePhone('');
    setCreateCity('');
    setCreateAddress('');
    setCreatePassword('');
    setGeneratePassword(true);
    setAutoVerifyEmail(true);
    setCreateIsVerified(true);
    setErrorMsg(null);
  };

  const handleOpenInspect = async (broker: BrokerProfile) => {
    setSelectedBroker(broker);
    setInspectedAuthStatus(null);
    setIsDetailOpen(true);
    try {
      const authMeta = await adminApiService.getAuthStatus(broker.id);
      setInspectedAuthStatus({
        emailVerified: authMeta.email_verified,
        disabled: authMeta.disabled,
      });
    } catch {
      // Non-fatal if backend is asleep or account created externally
    }
  };

  const handleOpenEdit = (broker: BrokerProfile) => {
    setSelectedBroker(broker);
    setEditCompanyName(broker.companyName || broker.name || '');
    setEditName(broker.fullName || broker.name || '');
    setEditPhone(broker.phone || '');
    setEditCity(broker.city || '');
    setEditAddress(broker.address || broker.location || '');
    setEditIsVerified(Boolean(broker.isVerified));
    const st = String(broker.status || 'online').toLowerCase();
    setEditStatus(st === 'blocked' ? 'blocked' : st === 'offline' ? 'offline' : 'online');
    setErrorMsg(null);
    setIsEditOpen(true);
  };

  const handleCreateSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    setErrorMsg(null);

    if (!generatePassword && createPassword.length < 8) {
      setErrorMsg('Password must be at least 8 characters long.');
      return;
    }

    setActionLoading(true);
    try {
      const res = await adminApiService.createBroker({
        name: createName.trim() || createCompanyName.trim(),
        company_name: createCompanyName.trim() || createName.trim(),
        email: createEmail.trim(),
        phone: createPhone.trim(),
        password: generatePassword ? undefined : createPassword,
        generate_password: generatePassword,
        city: createCity.trim(),
        address: createAddress.trim(),
        is_verified: createIsVerified,
        auto_verify_email: autoVerifyEmail,
        status: 'online',
      });

      setIsCreateOpen(false);
      resetCreateForm();
      setCreatedCredentials({
        title: 'Broker Account Created Successfully',
        uid: res.uid,
        email: res.email,
        password: res.temporary_password,
        emailVerified: res.email_verified,
      });
      showToast(`Created broker account for ${res.email}`);
    } catch (err: any) {
      setErrorMsg(err?.message || 'Failed to create broker account.');
    } finally {
      setActionLoading(false);
    }
  };

  const handleEditSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!selectedBroker) return;
    setErrorMsg(null);
    setActionLoading(true);
    try {
      await adminApiService.updateBroker(selectedBroker.id, {
        name: editName.trim(),
        company_name: editCompanyName.trim(),
        phone: editPhone.trim(),
        city: editCity.trim(),
        address: editAddress.trim(),
        is_verified: editIsVerified,
        status: editStatus,
      });
      setIsEditOpen(false);
      showToast(`Updated profile for ${editCompanyName || editName}`);
    } catch (err: any) {
      setErrorMsg(err?.message || 'Failed to update broker profile.');
    } finally {
      setActionLoading(false);
    }
  };

  const handleResetPasswordSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!selectedBroker) return;
    setErrorMsg(null);
    if (!resetGeneratePwd && resetNewPwd.length < 8) {
      setErrorMsg('New password must be at least 8 characters long.');
      return;
    }
    setActionLoading(true);
    try {
      const res = await adminApiService.resetBrokerPassword(selectedBroker.id, {
        new_password: resetGeneratePwd ? undefined : resetNewPwd,
        generate_password: resetGeneratePwd,
        generate_reset_link: false,
      });
      setIsResetPwdOpen(false);
      setResetNewPwd('');
      setCreatedCredentials({
        title: 'Broker Password Reset Complete',
        uid: selectedBroker.id,
        email: selectedBroker.email || '',
        password: res.temporary_password,
        resetLink: res.reset_link,
      });
      showToast('Broker password updated securely.');
    } catch (err: any) {
      setErrorMsg(err?.message || 'Failed to reset broker password.');
    } finally {
      setActionLoading(false);
    }
  };

  const handleToggleVerify = async (broker: BrokerProfile) => {
    setActionLoading(true);
    try {
      await verifyBroker(broker.id, !broker.isVerified, adminId, adminEmail);
    } catch (err) {
      console.error('Failed to update verification:', err);
    } finally {
      setActionLoading(false);
    }
  };

  const handleToggleBlock = async (broker: BrokerProfile) => {
    const newStatus = broker.status === 'blocked' ? 'active' : 'blocked';
    setActionLoading(true);
    try {
      await updateBrokerStatus(broker.id, newStatus, adminId, adminEmail);
      showToast(
        newStatus === 'blocked'
          ? `Broker ${broker.companyName || broker.name} deactivated.`
          : `Broker ${broker.companyName || broker.name} activated.`
      );
    } catch (err: any) {
      setErrorMsg(err?.message || 'Failed to update broker status.');
    } finally {
      setActionLoading(false);
    }
  };

  const handleDelete = async () => {
    if (!selectedBroker) return;
    setActionLoading(true);
    setErrorMsg(null);
    try {
      await deleteBrokerDoc(selectedBroker.id, adminId, adminEmail, forceDelete);
      setIsDeleteModalOpen(false);
      setForceDelete(false);
      setSelectedBroker(null);
      showToast('Broker account deleted cleanly. Business order records preserved.');
    } catch (err: any) {
      setErrorMsg(err?.message || 'Failed to delete broker.');
    } finally {
      setActionLoading(false);
    }
  };

  const columns: Column<BrokerProfile>[] = [
    {
      key: 'companyName',
      header: 'Broker Name & ID',
      sortable: true,
      render: (b) => (
        <div className="flex items-center gap-3">
          <div className="w-10 h-10 rounded-xl bg-purple-500/10 border border-purple-500/20 flex items-center justify-center font-bold text-purple-400 overflow-hidden shrink-0">
            {b.profileImage ? (
              <img
                src={b.profileImage}
                alt={b.companyName || b.name}
                className="w-full h-full object-cover"
              />
            ) : (
              <Building className="w-5 h-5 text-purple-400" />
            )}
          </div>
          <div className="min-w-0">
            <div className="flex items-center gap-1.5">
              <p className="font-semibold text-white truncate">
                {b.companyName || b.name || 'Unnamed Broker'}
              </p>
              {b.isVerified && (
                <span title="Verified Broker">
                  <ShieldCheck className="w-4 h-4 text-sky-400 shrink-0" />
                </span>
              )}
            </div>
            <p className="text-[11px] text-slate-400 font-mono truncate">{b.id}</p>
          </div>
        </div>
      ),
    },
    {
      key: 'email',
      header: 'Email / Phone',
      render: (b) => (
        <div className="text-xs">
          <p className="text-slate-200">{b.email || '—'}</p>
          <p className="text-slate-500">{b.phone || '—'}</p>
        </div>
      ),
    },
    {
      key: 'rating',
      header: 'Rating',
      sortable: true,
      render: (b) => (
        <div className="flex items-center gap-1 text-amber-400 font-semibold text-xs">
          <Star className="w-3.5 h-3.5 fill-amber-400" />
          <span>{b.rating ? Number(b.rating).toFixed(1) : '0.0'}</span>
        </div>
      ),
    },
    {
      key: 'completed_requests',
      header: 'Orders',
      render: (b) => {
        const stats = brokerStatsMap.get(b.id);
        return (
          <div className="text-xs">
            <span className="font-bold text-white">{stats?.completedOrders ?? 0}</span>
            <span className="text-slate-500 ml-1">completed</span>
          </div>
        );
      },
    },
    {
      key: 'activeDrivers',
      header: 'Active Drivers',
      render: (b) => {
        const stats = brokerStatsMap.get(b.id);
        const activeCount = stats?.activeDrivers.length ?? 0;
        const totalAssigned = stats?.assignedDrivers.length ?? 0;
        return (
          <div className="flex items-center gap-1.5 text-xs">
            <Users className="w-3.5 h-3.5 text-cyan-400" />
            <span className="font-bold text-cyan-300">{activeCount}</span>
            <span className="text-slate-500">/ {totalAssigned}</span>
          </div>
        );
      },
    },
    {
      key: 'status',
      header: 'Account Status',
      sortable: true,
      render: (b) => {
        const st = String(b.status || 'active').toLowerCase();
        const isBlocked = st === 'blocked' || st === 'suspended';
        const isOffline = st === 'offline' || b.availability_status === 'offline';
        return (
          <div className="flex flex-col gap-1 items-start">
            <Badge variant={isBlocked ? 'danger' : isOffline ? 'neutral' : 'success'}>
              {isBlocked ? 'Blocked' : isOffline ? 'Offline' : 'Active'}
            </Badge>
            {b.isVerified && (
              <span className="text-[10px] text-sky-400 font-semibold">Verified Partner</span>
            )}
          </div>
        );
      },
    },
  ];

  const selectedStats = selectedBroker ? brokerStatsMap.get(selectedBroker.id) : null;

  return (
    <div className="space-y-6">
      <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-4">
        <div>
          <div className="flex items-center gap-2">
            <Briefcase className="w-6 h-6 text-purple-400" />
            <h2 className="text-2xl font-black text-white">Brokers & Freight Partners</h2>
          </div>
          <p className="text-xs text-slate-400 mt-1">
            Create Firebase-authenticated broker accounts, verify partners, and inspect assigned fleets.
          </p>
        </div>

        <div className="flex items-center gap-3 flex-wrap">
          <CsvExportButton dataset="brokers" />
          <div className="text-xs text-slate-400 bg-slate-900 px-3.5 py-2 rounded-xl border border-slate-800">
            <span>
              Verified:{' '}
              <strong className="text-sky-400">
                {brokers.filter((b) => b.isVerified).length}
              </strong>{' '}
              / {brokers.length}
            </span>
          </div>

          <button
            onClick={() => {
              resetCreateForm();
              setIsCreateOpen(true);
            }}
            className="flex items-center gap-2 px-4 py-2.5 rounded-xl bg-gradient-to-r from-purple-600 to-sky-500 hover:from-purple-500 hover:to-sky-400 text-white text-xs font-bold shadow-lg shadow-purple-500/20 transition-all"
          >
            <Plus className="w-4 h-4" />
            Create Broker Account
          </button>
        </div>
      </div>

      {bannerMsg && (
        <div className="p-3.5 rounded-xl bg-emerald-500/10 border border-emerald-500/30 flex items-center gap-2 text-xs text-emerald-300">
          <CheckCircle2 className="w-4 h-4 text-emerald-400 shrink-0" />
          <span>{bannerMsg}</span>
        </div>
      )}

      {errorMsg && !isCreateOpen && !isEditOpen && !isResetPwdOpen && !isDeleteModalOpen && (
        <div className="p-3.5 rounded-xl bg-rose-500/10 border border-rose-500/30 flex items-center gap-2 text-xs text-rose-300">
          <AlertTriangle className="w-4 h-4 text-rose-400 shrink-0" />
          <span>{errorMsg}</span>
        </div>
      )}

      <DataTable
        data={brokers}
        columns={columns}
        searchPlaceholder="Search brokers by company, name, email, Broker ID..."
        searchFields={['companyName', 'name', 'email', 'phone', 'address', 'id']}
        loading={loading}
        emptyMessage="No freight brokers found in Firestore 'Broker' collection"
        actions={(b) => (
          <div className="flex items-center gap-1">
            <button
              onClick={() => handleOpenInspect(b)}
              title="View Broker Profile"
              className="p-1.5 rounded-lg bg-slate-800 hover:bg-slate-700 text-slate-300 transition-colors"
            >
              <Eye className="w-4 h-4 text-purple-400" />
            </button>
            <button
              onClick={() => handleOpenEdit(b)}
              title="Edit Broker Profile"
              className="p-1.5 rounded-lg bg-slate-800 hover:bg-slate-700 text-slate-300 transition-colors"
            >
              <Pencil className="w-4 h-4 text-sky-400" />
            </button>
            <button
              onClick={() => {
                setSelectedBroker(b);
                setResetNewPwd('');
                setResetGeneratePwd(true);
                setErrorMsg(null);
                setIsResetPwdOpen(true);
              }}
              title="Reset Broker Password"
              className="p-1.5 rounded-lg bg-slate-800 hover:bg-slate-700 text-slate-300 transition-colors"
            >
              <KeyRound className="w-4 h-4 text-amber-400" />
            </button>
            <button
              onClick={() => handleToggleVerify(b)}
              disabled={actionLoading}
              title={b.isVerified ? 'Revoke Verification' : 'Grant Verification'}
              className={`p-1.5 rounded-lg transition-colors ${
                b.isVerified
                  ? 'bg-sky-500/20 text-sky-400 hover:bg-sky-500/30'
                  : 'bg-slate-800 hover:bg-slate-700 text-slate-400'
              }`}
            >
              <ShieldCheck className="w-4 h-4" />
            </button>
            <button
              onClick={() => handleToggleBlock(b)}
              disabled={actionLoading}
              title={b.status === 'blocked' ? 'Activate Broker' : 'Deactivate / Block Broker'}
              className={`p-1.5 rounded-lg transition-colors ${
                b.status === 'blocked'
                  ? 'bg-emerald-500/20 text-emerald-400 hover:bg-emerald-500/30'
                  : 'bg-amber-500/20 text-amber-400 hover:bg-amber-500/30'
              }`}
            >
              {b.status === 'blocked' ? (
                <CheckCircle2 className="w-4 h-4" />
              ) : (
                <Ban className="w-4 h-4" />
              )}
            </button>
            <button
              onClick={() => {
                setSelectedBroker(b);
                setForceDelete(false);
                setErrorMsg(null);
                setIsDeleteModalOpen(true);
              }}
              title="Delete Broker"
              className="p-1.5 rounded-lg bg-rose-500/20 hover:bg-rose-500/30 text-rose-400 transition-colors"
            >
              <Trash2 className="w-4 h-4" />
            </button>
          </div>
        )}
      />

      {/* ─── Create Broker Modal ───────────────────────────────────────────── */}
      <Modal
        isOpen={isCreateOpen}
        onClose={() => setIsCreateOpen(false)}
        title="Create New Broker Account"
        maxWidth="lg"
      >
        <form onSubmit={handleCreateSubmit} className="space-y-4">
          {errorMsg && (
            <div className="p-3 rounded-xl bg-rose-500/15 border border-rose-500/30 text-xs text-rose-300">
              {errorMsg}
            </div>
          )}

          <div className="grid grid-cols-1 sm:grid-cols-2 gap-4">
            <div>
              <label className="block text-xs font-semibold text-slate-400 mb-1">
                Company / Brokerage Name *
              </label>
              <input
                type="text"
                required
                value={createCompanyName}
                onChange={(e) => setCreateCompanyName(e.target.value)}
                placeholder="e.g. Pak-Swift Logistics Co."
                className="w-full px-3.5 py-2 bg-slate-950 border border-slate-700 rounded-xl text-xs text-white focus:outline-none focus:border-purple-500"
              />
            </div>

            <div>
              <label className="block text-xs font-semibold text-slate-400 mb-1">
                Contact Person Name *
              </label>
              <input
                type="text"
                required
                value={createName}
                onChange={(e) => setCreateName(e.target.value)}
                placeholder="e.g. Tariq Mahmood"
                className="w-full px-3.5 py-2 bg-slate-950 border border-slate-700 rounded-xl text-xs text-white focus:outline-none focus:border-purple-500"
              />
            </div>

            <div>
              <label className="block text-xs font-semibold text-slate-400 mb-1">
                Authentication Email *
              </label>
              <input
                type="email"
                required
                value={createEmail}
                onChange={(e) => setCreateEmail(e.target.value)}
                placeholder="broker@company.com"
                className="w-full px-3.5 py-2 bg-slate-950 border border-slate-700 rounded-xl text-xs text-white focus:outline-none focus:border-purple-500"
              />
            </div>

            <div>
              <label className="block text-xs font-semibold text-slate-400 mb-1">
                Phone Number *
              </label>
              <input
                type="text"
                required
                value={createPhone}
                onChange={(e) => setCreatePhone(e.target.value)}
                placeholder="03001234567"
                className="w-full px-3.5 py-2 bg-slate-950 border border-slate-700 rounded-xl text-xs text-white focus:outline-none focus:border-purple-500"
              />
            </div>

            <div>
              <label className="block text-xs font-semibold text-slate-400 mb-1">City</label>
              <input
                type="text"
                value={createCity}
                onChange={(e) => setCreateCity(e.target.value)}
                placeholder="e.g. Lahore"
                className="w-full px-3.5 py-2 bg-slate-950 border border-slate-700 rounded-xl text-xs text-white focus:outline-none focus:border-purple-500"
              />
            </div>

            <div>
              <label className="block text-xs font-semibold text-slate-400 mb-1">
                Office / Terminal Address
              </label>
              <input
                type="text"
                value={createAddress}
                onChange={(e) => setCreateAddress(e.target.value)}
                placeholder="Plot 14, Goods Forwarding Terminal"
                className="w-full px-3.5 py-2 bg-slate-950 border border-slate-700 rounded-xl text-xs text-white focus:outline-none focus:border-purple-500"
              />
            </div>
          </div>

          {/* Password setup */}
          <div className="p-4 rounded-xl bg-slate-950/70 border border-slate-800 space-y-3">
            <div className="flex items-center justify-between">
              <span className="text-xs font-semibold text-slate-200">Initial Login Password</span>
              <label className="flex items-center gap-2 text-xs text-sky-300 cursor-pointer">
                <input
                  type="checkbox"
                  checked={generatePassword}
                  onChange={(e) => setGeneratePassword(e.target.checked)}
                  className="rounded border-slate-600"
                />
                Auto-generate secure password
              </label>
            </div>

            {!generatePassword && (
              <input
                type="password"
                minLength={8}
                required
                value={createPassword}
                onChange={(e) => setCreatePassword(e.target.value)}
                placeholder="Enter password (minimum 8 characters)"
                className="w-full px-3.5 py-2 bg-slate-900 border border-slate-700 rounded-xl text-xs text-white focus:outline-none focus:border-purple-500"
              />
            )}

            <div className="grid grid-cols-1 sm:grid-cols-2 gap-2 pt-1">
              <label className="flex items-center gap-2 text-xs text-slate-300 cursor-pointer">
                <input
                  type="checkbox"
                  checked={autoVerifyEmail}
                  onChange={(e) => setAutoVerifyEmail(e.target.checked)}
                  className="rounded border-slate-600"
                />
                Auto-verify email (skip inbox verification)
              </label>

              <label className="flex items-center gap-2 text-xs text-slate-300 cursor-pointer">
                <input
                  type="checkbox"
                  checked={createIsVerified}
                  onChange={(e) => setCreateIsVerified(e.target.checked)}
                  className="rounded border-slate-600"
                />
                Grant Verified Partner badge
              </label>
            </div>
          </div>

          <div className="flex justify-end gap-3 pt-2">
            <button
              type="button"
              onClick={() => setIsCreateOpen(false)}
              disabled={actionLoading}
              className="px-4 py-2 bg-slate-800 hover:bg-slate-700 text-slate-300 rounded-xl text-xs font-semibold"
            >
              Cancel
            </button>
            <button
              type="submit"
              disabled={actionLoading}
              className="px-5 py-2 bg-purple-600 hover:bg-purple-500 text-white rounded-xl text-xs font-bold transition-colors disabled:opacity-60"
            >
              {actionLoading ? 'Creating Account...' : 'Create Broker Account'}
            </button>
          </div>
        </form>
      </Modal>

      {/* ─── Secure Credentials Created / Reset Modal ──────────────────────── */}
      <Modal
        isOpen={Boolean(createdCredentials)}
        onClose={() => setCreatedCredentials(null)}
        title={createdCredentials?.title || 'Credentials'}
        maxWidth="md"
      >
        {createdCredentials && (
          <div className="space-y-4">
            <div className="p-3.5 rounded-xl bg-amber-500/10 border border-amber-500/30 text-xs text-amber-200 flex gap-2.5">
              <KeyRound className="w-4 h-4 text-amber-400 shrink-0 mt-0.5" />
              <span>
                Save these login credentials now. Passwords are <strong>never stored in Firestore</strong> and cannot be retrieved after closing this dialog.
              </span>
            </div>

            <div className="space-y-2.5 text-xs">
              <div className="p-3 rounded-xl bg-slate-950 border border-slate-800 flex items-center justify-between gap-2">
                <div>
                  <span className="text-slate-500 block">Broker ID (UID)</span>
                  <span className="font-mono text-purple-300">{createdCredentials.uid}</span>
                </div>
                <button
                  onClick={() => copyToClipboard('uid', createdCredentials.uid)}
                  className="p-1.5 rounded-lg bg-slate-800 hover:bg-slate-700 text-slate-300"
                >
                  {copiedField === 'uid' ? <Check className="w-3.5 h-3.5 text-emerald-400" /> : <Copy className="w-3.5 h-3.5" />}
                </button>
              </div>

              <div className="p-3 rounded-xl bg-slate-950 border border-slate-800 flex items-center justify-between gap-2">
                <div>
                  <span className="text-slate-500 block">Login Email</span>
                  <span className="font-mono text-white">{createdCredentials.email}</span>
                </div>
                <button
                  onClick={() => copyToClipboard('email', createdCredentials.email)}
                  className="p-1.5 rounded-lg bg-slate-800 hover:bg-slate-700 text-slate-300"
                >
                  {copiedField === 'email' ? <Check className="w-3.5 h-3.5 text-emerald-400" /> : <Copy className="w-3.5 h-3.5" />}
                </button>
              </div>

              {createdCredentials.password && (
                <div className="p-3 rounded-xl bg-slate-950 border border-emerald-500/30 flex items-center justify-between gap-2">
                  <div>
                    <span className="text-slate-500 block">Temporary / Initial Password</span>
                    <span className="font-mono text-emerald-300 font-bold text-sm">
                      {createdCredentials.password}
                    </span>
                  </div>
                  <button
                    onClick={() => copyToClipboard('pwd', createdCredentials.password!)}
                    className="p-1.5 rounded-lg bg-slate-800 hover:bg-slate-700 text-slate-300"
                  >
                    {copiedField === 'pwd' ? <Check className="w-3.5 h-3.5 text-emerald-400" /> : <Copy className="w-3.5 h-3.5" />}
                  </button>
                </div>
              )}

              {createdCredentials.emailVerified !== undefined && (
                <div className="p-3 rounded-xl bg-slate-950 border border-slate-800 flex items-center justify-between">
                  <span className="text-slate-500">Email Verification Status</span>
                  <Badge variant={createdCredentials.emailVerified ? 'success' : 'warning'}>
                    {createdCredentials.emailVerified ? 'Auto-Verified' : 'Pending User Verification'}
                  </Badge>
                </div>
              )}
            </div>

            <div className="flex justify-end pt-2">
              <button
                onClick={() => setCreatedCredentials(null)}
                className="px-5 py-2 bg-purple-600 hover:bg-purple-500 text-white rounded-xl text-xs font-bold"
              >
                Done
              </button>
            </div>
          </div>
        )}
      </Modal>

      {/* ─── Edit Broker Modal ─────────────────────────────────────────────── */}
      <Modal
        isOpen={isEditOpen}
        onClose={() => setIsEditOpen(false)}
        title="Edit Broker Profile"
        maxWidth="lg"
      >
        <form onSubmit={handleEditSubmit} className="space-y-4">
          {errorMsg && (
            <div className="p-3 rounded-xl bg-rose-500/15 border border-rose-500/30 text-xs text-rose-300">
              {errorMsg}
            </div>
          )}

          <div className="grid grid-cols-1 sm:grid-cols-2 gap-4">
            <div>
              <label className="block text-xs font-semibold text-slate-400 mb-1">
                Company / Brokerage Name *
              </label>
              <input
                type="text"
                required
                value={editCompanyName}
                onChange={(e) => setEditCompanyName(e.target.value)}
                className="w-full px-3.5 py-2 bg-slate-950 border border-slate-700 rounded-xl text-xs text-white focus:outline-none focus:border-purple-500"
              />
            </div>

            <div>
              <label className="block text-xs font-semibold text-slate-400 mb-1">
                Contact Person Name *
              </label>
              <input
                type="text"
                required
                value={editName}
                onChange={(e) => setEditName(e.target.value)}
                className="w-full px-3.5 py-2 bg-slate-950 border border-slate-700 rounded-xl text-xs text-white focus:outline-none focus:border-purple-500"
              />
            </div>

            <div>
              <label className="block text-xs font-semibold text-slate-400 mb-1">Phone *</label>
              <input
                type="text"
                required
                value={editPhone}
                onChange={(e) => setEditPhone(e.target.value)}
                className="w-full px-3.5 py-2 bg-slate-950 border border-slate-700 rounded-xl text-xs text-white focus:outline-none focus:border-purple-500"
              />
            </div>

            <div>
              <label className="block text-xs font-semibold text-slate-400 mb-1">City</label>
              <input
                type="text"
                value={editCity}
                onChange={(e) => setEditCity(e.target.value)}
                className="w-full px-3.5 py-2 bg-slate-950 border border-slate-700 rounded-xl text-xs text-white focus:outline-none focus:border-purple-500"
              />
            </div>

            <div className="sm:col-span-2">
              <label className="block text-xs font-semibold text-slate-400 mb-1">Address</label>
              <input
                type="text"
                value={editAddress}
                onChange={(e) => setEditAddress(e.target.value)}
                className="w-full px-3.5 py-2 bg-slate-950 border border-slate-700 rounded-xl text-xs text-white focus:outline-none focus:border-purple-500"
              />
            </div>

            <div>
              <label className="block text-xs font-semibold text-slate-400 mb-1">Account Status</label>
              <select
                value={editStatus}
                onChange={(e) => setEditStatus(e.target.value as any)}
                className="w-full px-3.5 py-2 bg-slate-950 border border-slate-700 rounded-xl text-xs text-white focus:outline-none focus:border-purple-500"
              >
                <option value="online">Active / Online</option>
                <option value="offline">Offline</option>
                <option value="blocked">Deactivated / Blocked</option>
              </select>
            </div>

            <div className="flex items-end pb-2">
              <label className="flex items-center gap-2 text-xs text-slate-300 cursor-pointer">
                <input
                  type="checkbox"
                  checked={editIsVerified}
                  onChange={(e) => setEditIsVerified(e.target.checked)}
                  className="rounded border-slate-600"
                />
                Verified Partner Badge
              </label>
            </div>
          </div>

          <div className="flex justify-end gap-3 pt-2">
            <button
              type="button"
              onClick={() => setIsEditOpen(false)}
              disabled={actionLoading}
              className="px-4 py-2 bg-slate-800 hover:bg-slate-700 text-slate-300 rounded-xl text-xs font-semibold"
            >
              Cancel
            </button>
            <button
              type="submit"
              disabled={actionLoading}
              className="px-5 py-2 bg-sky-600 hover:bg-sky-500 text-white rounded-xl text-xs font-bold"
            >
              {actionLoading ? 'Saving...' : 'Save Changes'}
            </button>
          </div>
        </form>
      </Modal>

      {/* ─── Reset Password Modal ──────────────────────────────────────────── */}
      <Modal
        isOpen={isResetPwdOpen}
        onClose={() => setIsResetPwdOpen(false)}
        title="Reset Broker Password"
        maxWidth="md"
      >
        <form onSubmit={handleResetPasswordSubmit} className="space-y-4">
          {errorMsg && (
            <div className="p-3 rounded-xl bg-rose-500/15 border border-rose-500/30 text-xs text-rose-300">
              {errorMsg}
            </div>
          )}

          <p className="text-xs text-slate-300">
            Resetting password for{' '}
            <strong className="text-white">{selectedBroker?.companyName || selectedBroker?.name}</strong>{' '}
            (<span className="font-mono text-sky-400">{selectedBroker?.email}</span>).
          </p>

          <label className="flex items-center gap-2 text-xs text-sky-300 cursor-pointer">
            <input
              type="checkbox"
              checked={resetGeneratePwd}
              onChange={(e) => setResetGeneratePwd(e.target.checked)}
              className="rounded border-slate-600"
            />
            Generate secure temporary password automatically
          </label>

          {!resetGeneratePwd && (
            <input
              type="password"
              minLength={8}
              required
              value={resetNewPwd}
              onChange={(e) => setResetNewPwd(e.target.value)}
              placeholder="Enter new password (min 8 chars)"
              className="w-full px-3.5 py-2 bg-slate-950 border border-slate-700 rounded-xl text-xs text-white focus:outline-none focus:border-amber-500"
            />
          )}

          <div className="flex justify-end gap-3 pt-2">
            <button
              type="button"
              onClick={() => setIsResetPwdOpen(false)}
              className="px-4 py-2 bg-slate-800 hover:bg-slate-700 text-slate-300 rounded-xl text-xs font-semibold"
            >
              Cancel
            </button>
            <button
              type="submit"
              disabled={actionLoading}
              className="px-4 py-2 bg-amber-600 hover:bg-amber-500 text-white rounded-xl text-xs font-bold"
            >
              {actionLoading ? 'Resetting...' : 'Reset Password'}
            </button>
          </div>
        </form>
      </Modal>

      {/* ─── Broker Profile Inspection Modal ───────────────────────────────── */}
      <Modal
        isOpen={isDetailOpen}
        onClose={() => setIsDetailOpen(false)}
        title="Broker Profile & Fleet Intelligence"
        maxWidth="2xl"
      >
        {selectedBroker && (
          <div className="space-y-6">
            <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-4 pb-4 border-b border-slate-800">
              <div className="flex items-center gap-4">
                <div className="w-16 h-16 rounded-2xl bg-purple-500/10 border border-purple-500/30 flex items-center justify-center font-bold text-2xl text-purple-400 overflow-hidden shrink-0">
                  {selectedBroker.profileImage ? (
                    <img
                      src={selectedBroker.profileImage}
                      alt={selectedBroker.companyName}
                      className="w-full h-full object-cover"
                    />
                  ) : (
                    <Building className="w-8 h-8" />
                  )}
                </div>
                <div>
                  <div className="flex items-center gap-2 flex-wrap">
                    <h4 className="text-lg font-bold text-white">
                      {selectedBroker.companyName || selectedBroker.name || 'Unnamed Broker'}
                    </h4>
                    {selectedBroker.isVerified && (
                      <Badge variant="info">Verified Partner</Badge>
                    )}
                    <Badge variant={selectedBroker.status === 'blocked' ? 'danger' : 'success'}>
                      {selectedBroker.status === 'blocked' ? 'Blocked' : 'Active'}
                    </Badge>
                  </div>
                  <p className="text-xs font-mono text-purple-400 mt-0.5">
                    Broker ID: {selectedBroker.id}
                  </p>
                  <p className="text-xs text-slate-400 mt-0.5">
                    Contact: <strong className="text-slate-200">{selectedBroker.fullName || selectedBroker.name || '—'}</strong>
                  </p>
                </div>
              </div>

              {inspectedAuthStatus && (
                <div className="flex flex-col items-end gap-1">
                  <Badge variant={inspectedAuthStatus.emailVerified ? 'success' : 'warning'}>
                    {inspectedAuthStatus.emailVerified ? 'Auth Email Verified' : 'Email Pending Verification'}
                  </Badge>
                </div>
              )}
            </div>

            {/* Key Performance & Fleet Summary */}
            <div className="grid grid-cols-2 sm:grid-cols-4 gap-3 text-xs">
              <div className="p-3 rounded-xl bg-slate-950/70 border border-slate-800">
                <span className="text-slate-500 block mb-1">Rating</span>
                <div className="flex items-center gap-1 text-amber-400 font-bold text-base">
                  <Star className="w-4 h-4 fill-amber-400" />
                  {selectedBroker.rating ? Number(selectedBroker.rating).toFixed(1) : '0.0'}
                </div>
              </div>

              <div className="p-3 rounded-xl bg-slate-950/70 border border-slate-800">
                <span className="text-slate-500 block mb-1">Success / Completion</span>
                <span className="text-emerald-400 font-bold text-base">
                  {Math.min(100, Number(selectedBroker.completion_rate || 0)).toFixed(0)}%
                </span>
              </div>

              <div className="p-3 rounded-xl bg-slate-950/70 border border-slate-800">
                <span className="text-slate-500 block mb-1">Completed / Active Orders</span>
                <div className="flex items-center gap-1.5 font-bold text-base text-white">
                  <PackageCheck className="w-4 h-4 text-sky-400" />
                  <span>{selectedStats?.completedOrders ?? 0}</span>
                  <span className="text-xs text-slate-400 font-normal">
                    ({selectedStats?.activeOrders ?? 0} active)
                  </span>
                </div>
              </div>

              <div className="p-3 rounded-xl bg-slate-950/70 border border-slate-800">
                <span className="text-slate-500 block mb-1">Assigned / Available Drivers</span>
                <div className="flex items-center gap-1.5 font-bold text-base text-cyan-300">
                  <Truck className="w-4 h-4 text-cyan-400" />
                  <span>{selectedStats?.availableDrivers.length ?? 0}</span>
                  <span className="text-xs text-slate-400 font-normal">
                    / {selectedStats?.assignedDrivers.length ?? 0} total
                  </span>
                </div>
              </div>
            </div>

            {/* Contact & Address */}
            <div className="grid grid-cols-1 sm:grid-cols-2 gap-4 text-xs">
              <div className="p-3.5 rounded-xl bg-slate-950/60 border border-slate-800">
                <span className="text-slate-500 font-semibold uppercase flex items-center gap-1.5 mb-1">
                  <Mail className="w-3.5 h-3.5 text-slate-400" /> Authentication Email
                </span>
                <p className="text-slate-200 font-medium">{selectedBroker.email || '—'}</p>
              </div>

              <div className="p-3.5 rounded-xl bg-slate-950/60 border border-slate-800">
                <span className="text-slate-500 font-semibold uppercase flex items-center gap-1.5 mb-1">
                  <Phone className="w-3.5 h-3.5 text-slate-400" /> Phone
                </span>
                <p className="text-slate-200 font-medium">{selectedBroker.phone || '—'}</p>
              </div>

              <div className="p-3.5 rounded-xl bg-slate-950/60 border border-slate-800 sm:col-span-2">
                <span className="text-slate-500 font-semibold uppercase flex items-center gap-1.5 mb-1">
                  <MapPin className="w-3.5 h-3.5 text-slate-400" /> Operational Hub / Address
                </span>
                <p className="text-slate-200 font-medium">
                  {[selectedBroker.address || selectedBroker.location, selectedBroker.city]
                    .filter(Boolean)
                    .join(', ') || 'No location registered'}
                </p>
              </div>
            </div>

            {/* Available Vehicle Types */}
            <div className="space-y-2">
              <span className="text-xs font-semibold text-slate-400 uppercase tracking-wider">
                Vehicle Types Available Through Assigned Drivers
              </span>
              {selectedStats && selectedStats.vehicleTypes.length > 0 ? (
                <div className="flex flex-wrap gap-2">
                  {selectedStats.vehicleTypes.map((vt) => (
                    <Badge key={vt} variant="info">
                      {vt}
                    </Badge>
                  ))}
                </div>
              ) : (
                <p className="text-xs text-slate-500">
                  No active vehicles currently linked to this broker.
                </p>
              )}
            </div>

            {/* Assigned Drivers List */}
            <div className="space-y-2">
              <span className="text-xs font-semibold text-slate-400 uppercase tracking-wider">
                Assigned Fleet Drivers ({selectedStats?.assignedDrivers.length ?? 0})
              </span>
              {selectedStats && selectedStats.assignedDrivers.length > 0 ? (
                <div className="space-y-2 max-h-48 overflow-y-auto pr-1">
                  {selectedStats.assignedDrivers.map((drv) => (
                    <div
                      key={drv.id}
                      className="p-3 rounded-xl bg-slate-950/70 border border-slate-800 flex items-center justify-between text-xs"
                    >
                      <div>
                        <p className="font-semibold text-white">
                          {drv.name || drv.fullName}
                        </p>
                        <p className="text-slate-400 font-mono">
                          {drv.vehicleType || 'No vehicle'} • {drv.vehicleNumber || '—'}
                        </p>
                      </div>
                      <div className="flex items-center gap-2">
                        <Badge variant={drv.isAvailable ? 'success' : 'neutral'} size="sm">
                          {drv.isAvailable ? 'Online' : 'Offline'}
                        </Badge>
                        {drv.status === 'blocked' && (
                          <Badge variant="danger" size="sm">
                            Blocked
                          </Badge>
                        )}
                      </div>
                    </div>
                  ))}
                </div>
              ) : (
                <p className="text-xs text-slate-500">No drivers assigned to this broker yet.</p>
              )}
            </div>

            <div className="pt-4 border-t border-slate-800 flex justify-between gap-3">
              <button
                onClick={() => {
                  setIsDetailOpen(false);
                  handleOpenEdit(selectedBroker);
                }}
                className="px-4 py-2 bg-sky-600/20 hover:bg-sky-600/30 text-sky-300 border border-sky-500/30 rounded-xl text-xs font-semibold"
              >
                Edit Profile
              </button>
              <button
                onClick={() => setIsDetailOpen(false)}
                className="px-4 py-2 bg-slate-800 hover:bg-slate-700 text-slate-200 rounded-xl text-xs font-semibold"
              >
                Close
              </button>
            </div>
          </div>
        )}
      </Modal>

      {/* ─── Delete Confirmation Modal ──────────────────────────────────────── */}
      <Modal
        isOpen={isDeleteModalOpen}
        onClose={() => setIsDeleteModalOpen(false)}
        title="Delete Broker Account"
        maxWidth="md"
      >
        <div className="space-y-4">
          {errorMsg && (
            <div className="p-3 rounded-xl bg-rose-500/15 border border-rose-500/30 text-xs text-rose-300 space-y-2">
              <p>{errorMsg}</p>
              <label className="flex items-center gap-2 text-amber-300 cursor-pointer pt-1">
                <input
                  type="checkbox"
                  checked={forceDelete}
                  onChange={(e) => setForceDelete(e.target.checked)}
                />
                Force delete broker account anyway (business orders are preserved)
              </label>
            </div>
          )}

          <p className="text-sm text-slate-300">
            Are you sure you want to permanently delete broker{' '}
            <strong className="text-white">
              {selectedBroker?.companyName || selectedBroker?.name}
            </strong>
            ? Their Firebase Auth account will be removed, assigned drivers will be unlinked, and historical Orders/Reviews will be preserved.
          </p>

          <div className="flex items-center justify-end gap-3 pt-2">
            <button
              onClick={() => setIsDeleteModalOpen(false)}
              disabled={actionLoading}
              className="px-4 py-2 bg-slate-800 hover:bg-slate-700 text-slate-300 rounded-xl text-xs font-semibold"
            >
              Cancel
            </button>
            <button
              onClick={handleDelete}
              disabled={actionLoading}
              className="px-4 py-2 bg-rose-600 hover:bg-rose-500 text-white rounded-xl text-xs font-semibold transition-colors"
            >
              {actionLoading ? 'Deleting...' : 'Confirm Delete'}
            </button>
          </div>
        </div>
      </Modal>
    </div>
  );
};
