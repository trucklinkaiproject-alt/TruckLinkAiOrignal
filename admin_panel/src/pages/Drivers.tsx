import React, { useEffect, useMemo, useState } from 'react';
import { DataTable, Column } from '../components/common/DataTable';
import { Badge } from '../components/common/Badge';
import { Modal } from '../components/common/Modal';
import {
  subscribeDrivers,
  subscribeBrokers,
  subscribeOrders,
  updateDriverStatus,
  deleteDriverDoc,
} from '../services/firestoreService';
import {
  adminApiService,
  CANONICAL_VEHICLE_TYPES,
  CanonicalVehicleType,
} from '../services/adminApiService';
import { BrokerProfile, DriverProfile, OrderItem } from '../types/models';
import {
  evaluateAdminDriverStatus,
  evaluateBrokerNetworkStatus,
} from '../utils/driverStatus';
import { useAuth } from '../context/AuthContext';
import {
  Truck,
  Ban,
  CheckCircle2,
  Trash2,
  Eye,
  Star,
  Phone,
  Mail,
  CreditCard,
  FileBadge,
  MapPin,
  Car,
  Plus,
  Pencil,
  KeyRound,
  Copy,
  Check,
  Building,
  AlertTriangle,
} from 'lucide-react';
import { CsvExportButton } from '../components/common/CsvExportButton';

export const Drivers: React.FC = () => {
  const [drivers, setDrivers] = useState<DriverProfile[]>([]);
  const [brokers, setBrokers] = useState<BrokerProfile[]>([]);
  const [orders, setOrders] = useState<OrderItem[]>([]);
  const [loading, setLoading] = useState(true);

  const [selectedDriver, setSelectedDriver] = useState<DriverProfile | null>(null);
  const [isDetailOpen, setIsDetailOpen] = useState(false);
  const [isCreateOpen, setIsCreateOpen] = useState(false);
  const [isEditOpen, setIsEditOpen] = useState(false);
  const [isResetPwdOpen, setIsResetPwdOpen] = useState(false);
  const [isDeleteModalOpen, setIsDeleteModalOpen] = useState(false);
  const [forceDelete, setForceDelete] = useState(false);

  const [actionLoading, setActionLoading] = useState(false);
  const [errorMsg, setErrorMsg] = useState<string | null>(null);
  const [bannerMsg, setBannerMsg] = useState<string | null>(null);
  const [presenceTick, setPresenceTick] = useState(0);
  const [inspectedAuthStatus, setInspectedAuthStatus] = useState<{
    emailVerified?: boolean | null;
    disabled?: boolean | null;
  } | null>(null);

  // Create Driver state
  const [createName, setCreateName] = useState('');
  const [createEmail, setCreateEmail] = useState('');
  const [createPhone, setCreatePhone] = useState('');
  const [createPassword, setCreatePassword] = useState('');
  const [generatePassword, setGeneratePassword] = useState(true);
  const [createVehicleType, setCreateVehicleType] = useState<CanonicalVehicleType>('Truck');
  const [createVehicleNumber, setCreateVehicleNumber] = useState('');
  const [createVehicleAvailable, setCreateVehicleAvailable] = useState(true);
  const [createBrokerId, setCreateBrokerId] = useState('');
  const [createCnic, setCreateCnic] = useState('');
  const [createLicense, setCreateLicense] = useState('');
  const [autoVerifyEmail, setAutoVerifyEmail] = useState(true);

  // Edit Driver state
  const [editName, setEditName] = useState('');
  const [editPhone, setEditPhone] = useState('');
  const [editVehicleType, setEditVehicleType] = useState<CanonicalVehicleType>('Truck');
  const [editVehicleNumber, setEditVehicleNumber] = useState('');
  const [editVehicleAvailable, setEditVehicleAvailable] = useState(true);
  const [editBrokerId, setEditBrokerId] = useState('');
  const [editCnic, setEditCnic] = useState('');
  const [editLicense, setEditLicense] = useState('');
  const [editStatus, setEditStatus] = useState<'active' | 'offline' | 'blocked'>('active');

  // Reset Password state
  const [resetNewPwd, setResetNewPwd] = useState('');
  const [resetGeneratePwd, setResetGeneratePwd] = useState(true);

  // Secure one-time credentials dialog
  const [createdCredentials, setCreatedCredentials] = useState<{
    title: string;
    uid: string;
    email: string;
    password?: string | null;
    emailVerified?: boolean;
  } | null>(null);
  const [copiedField, setCopiedField] = useState<string | null>(null);

  const { adminProfile, currentUser } = useAuth();
  const adminEmail = currentUser?.email || adminProfile?.email || 'admin@trucklink.ai';
  const adminId = currentUser?.uid || adminProfile?.uid || 'admin';

  useEffect(() => {
    const unsubD = subscribeDrivers((data) => {
      setDrivers(data);
      setLoading(false);
    });
    const unsubB = subscribeBrokers((data) => setBrokers(data));
    const unsubO = subscribeOrders((data) => setOrders(data));
    const timer = window.setInterval(() => setPresenceTick((t) => t + 1), 30000);
    return () => {
      unsubD();
      unsubB();
      unsubO();
      window.clearInterval(timer);
    };
  }, []);

  const activeOrderDriverIds = useMemo(() => {
    const activeStatuses = new Set([
      'assigned',
      'driver_assigned',
      'accepted_by_driver',
      'en_route',
      'in_transit',
      'picked_up',
      'arrived',
      'in_progress',
      'on_ride',
      'started',
    ]);
    const set = new Set<string>();
    orders.forEach((o: any) => {
      const st = String(o.status || '').toLowerCase().trim();
      if (!activeStatuses.has(st)) return;
      const dId = String(
        o.assigned_driver_id || o.assignedDriverId || o.driver_id || o.driverId || ''
      ).trim();
      if (dId) set.add(dId);
    });
    return set;
  }, [orders]);

  const brokerMap = useMemo(() => {
    const map = new Map<string, BrokerProfile>();
    brokers.forEach((b) => {
      map.set(b.id, b);
    });
    return map;
  }, [brokers]);

  const brokerNameMap = useMemo(() => {
    const map = new Map<string, string>();
    brokers.forEach((b) => {
      map.set(b.id, b.companyName || b.name || 'Broker');
    });
    return map;
  }, [brokers]);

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
    setCreateName('');
    setCreateEmail('');
    setCreatePhone('');
    setCreatePassword('');
    setGeneratePassword(true);
    setCreateVehicleType('Truck');
    setCreateVehicleNumber('');
    setCreateVehicleAvailable(true);
    setCreateBrokerId('');
    setCreateCnic('');
    setCreateLicense('');
    setAutoVerifyEmail(true);
    setErrorMsg(null);
  };

  const handleOpenInspect = async (driver: DriverProfile) => {
    setSelectedDriver(driver);
    setInspectedAuthStatus(null);
    setIsDetailOpen(true);
    try {
      const authMeta = await adminApiService.getAuthStatus(driver.id);
      setInspectedAuthStatus({
        emailVerified: authMeta.email_verified,
        disabled: authMeta.disabled,
      });
    } catch {
      // Non-fatal
    }
  };

  const handleOpenEdit = (driver: DriverProfile) => {
    setSelectedDriver(driver);
    setEditName(driver.name || driver.fullName || '');
    setEditPhone(driver.phone || '');
    const matchedType = CANONICAL_VEHICLE_TYPES.find(
      (vt) => vt.toLowerCase() === (driver.vehicleType || '').toLowerCase()
    );
    setEditVehicleType(matchedType || 'Truck');
    setEditVehicleNumber(driver.vehicleNumber || '');
    setEditVehicleAvailable(Boolean(driver.isAvailable));
    setEditBrokerId(driver.brokerId || driver.broker_id || '');
    setEditCnic(driver.cnic || '');
    setEditLicense(driver.licenseNumber || '');
    const st = String(driver.status || 'active').toLowerCase();
    setEditStatus(st === 'blocked' ? 'blocked' : st === 'offline' ? 'offline' : 'active');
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
      const res = await adminApiService.createDriver({
        name: createName.trim(),
        email: createEmail.trim(),
        phone: createPhone.trim(),
        password: generatePassword ? undefined : createPassword,
        generate_password: generatePassword,
        vehicle_type: createVehicleType,
        vehicle_number: createVehicleNumber.trim().toUpperCase(),
        vehicle_available: createVehicleAvailable,
        broker_id: createBrokerId || undefined,
        cnic: createCnic.trim(),
        license_number: createLicense.trim(),
        auto_verify_email: autoVerifyEmail,
        status: 'active',
      });

      setIsCreateOpen(false);
      resetCreateForm();
      setCreatedCredentials({
        title: 'Driver Account Created Successfully',
        uid: res.uid,
        email: res.email,
        password: res.temporary_password,
        emailVerified: res.email_verified,
      });
      showToast(`Created driver account for ${res.email}`);
    } catch (err: any) {
      setErrorMsg(err?.message || 'Failed to create driver account.');
    } finally {
      setActionLoading(false);
    }
  };

  const handleEditSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!selectedDriver) return;
    setErrorMsg(null);
    setActionLoading(true);
    try {
      await adminApiService.updateDriver(selectedDriver.id, {
        name: editName.trim(),
        phone: editPhone.trim(),
        vehicle_type: editVehicleType,
        vehicle_number: editVehicleNumber.trim().toUpperCase(),
        vehicle_available: editVehicleAvailable,
        broker_id: editBrokerId || undefined,
        clear_broker: !editBrokerId,
        cnic: editCnic.trim(),
        license_number: editLicense.trim(),
        status: editStatus,
      });
      setIsEditOpen(false);
      showToast(`Updated driver profile for ${editName}`);
    } catch (err: any) {
      setErrorMsg(err?.message || 'Failed to update driver profile.');
    } finally {
      setActionLoading(false);
    }
  };

  const handleResetPasswordSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!selectedDriver) return;
    setErrorMsg(null);
    if (!resetGeneratePwd && resetNewPwd.length < 8) {
      setErrorMsg('New password must be at least 8 characters long.');
      return;
    }
    setActionLoading(true);
    try {
      const res = await adminApiService.resetDriverPassword(selectedDriver.id, {
        new_password: resetGeneratePwd ? undefined : resetNewPwd,
        generate_password: resetGeneratePwd,
        generate_reset_link: false,
      });
      setIsResetPwdOpen(false);
      setResetNewPwd('');
      setCreatedCredentials({
        title: 'Driver Password Reset Complete',
        uid: selectedDriver.id,
        email: selectedDriver.email || '',
        password: res.temporary_password,
      });
      showToast('Driver password updated securely.');
    } catch (err: any) {
      setErrorMsg(err?.message || 'Failed to reset driver password.');
    } finally {
      setActionLoading(false);
    }
  };

  const handleToggleBlock = async (driver: DriverProfile) => {
    const newStatus = driver.status === 'blocked' ? 'active' : 'blocked';
    setActionLoading(true);
    try {
      await updateDriverStatus(driver.id, newStatus, adminId, adminEmail);
      showToast(
        newStatus === 'blocked'
          ? `Driver ${driver.name} deactivated.`
          : `Driver ${driver.name} activated.`
      );
    } catch (err: any) {
      setErrorMsg(err?.message || 'Failed to update driver status.');
    } finally {
      setActionLoading(false);
    }
  };

  const handleDelete = async () => {
    if (!selectedDriver) return;
    setActionLoading(true);
    setErrorMsg(null);
    try {
      await deleteDriverDoc(selectedDriver.id, adminId, adminEmail, forceDelete);
      setIsDeleteModalOpen(false);
      setForceDelete(false);
      setSelectedDriver(null);
      showToast('Driver account deleted cleanly. Historical trip records preserved.');
    } catch (err: any) {
      setErrorMsg(err?.message || 'Failed to delete driver.');
    } finally {
      setActionLoading(false);
    }
  };

  const resolveDriverCoords = (d: DriverProfile): { lat?: number; lng?: number } => {
    const lat = d.currentLocation?.latitude ?? d.driverLatitude ?? d.driver_latitude ?? d.latitude;
    const lng = d.currentLocation?.longitude ?? d.driverLongitude ?? d.driver_longitude ?? d.longitude;
    if (
      typeof lat === 'number' &&
      typeof lng === 'number' &&
      (Math.abs(lat) > 0.001 || Math.abs(lng) > 0.001)
    ) {
      return { lat, lng };
    }
    return {};
  };

  const columns: Column<DriverProfile>[] = [
    {
      key: 'name',
      header: 'Driver Name & ID',
      sortable: true,
      render: (d) => (
        <div className="flex items-center gap-3">
          <div className="w-9 h-9 rounded-xl bg-cyan-500/10 border border-cyan-500/20 flex items-center justify-center font-bold text-cyan-400 shrink-0">
            <Truck className="w-5 h-5 text-cyan-400" />
          </div>
          <div className="min-w-0">
            <p className="font-semibold text-white truncate">
              {d.name || d.fullName || 'Fleet Driver'}
            </p>
            <p className="text-[11px] text-slate-400 font-mono truncate">{d.id}</p>
          </div>
        </div>
      ),
    },
    {
      key: 'email',
      header: 'Email / Phone',
      render: (d) => (
        <div className="text-xs">
          <p className="text-slate-200">{d.email || '—'}</p>
          <p className="text-slate-500">{d.phone || '—'}</p>
        </div>
      ),
    },
    {
      key: 'vehicleType',
      header: 'Onboarding',
      sortable: true,
      render: (d) => {
        const evalStatus = evaluateAdminDriverStatus(d);
        return (
          <div className="space-y-1">
            <Badge variant={evalStatus.isOnboarded ? 'success' : 'warning'} size="sm">
              {evalStatus.onboardingLabel}
            </Badge>
            <div className="text-xs">
              <span className={evalStatus.vehicleTypeLabel === 'Not Added' ? 'text-slate-400 italic' : 'font-medium text-white'}>
                {evalStatus.vehicleTypeLabel}
              </span>
              {evalStatus.vehicleNumberLabel !== 'Not Added' && (
                <p className="text-[11px] font-mono text-cyan-400">{evalStatus.vehicleNumberLabel}</p>
              )}
            </div>
          </div>
        );
      },
    },
    {
      key: 'brokerName',
      header: 'Broker Network',
      render: (d) => {
        const bId = d.brokerId || d.broker_id || '';
        const brokerObj = bId ? brokerMap.get(bId) : undefined;
        const bName = (bId && brokerNameMap.get(bId)) || d.brokerName || d.broker_name;
        if (!bId) {
          return <span className="text-xs text-slate-500">Unassigned</span>;
        }
        const brokerNet = evaluateBrokerNetworkStatus(brokerObj);
        return (
          <div className="text-xs space-y-1">
            <p className="text-purple-300 font-semibold">{bName || 'Assigned Broker'}</p>
            <div>
              <Badge variant={brokerNet.variant} size="sm">
                {brokerNet.label}
              </Badge>
            </div>
          </div>
        );
      },
    },
    {
      key: 'emailVerified',
      header: 'Verification',
      render: (d) => {
        const evalStatus = evaluateAdminDriverStatus(d);
        const variant =
          evalStatus.verificationLabel === 'Verified' ? 'success' : 'warning';
        return (
          <Badge variant={variant}>
            {evalStatus.verificationLabel}
          </Badge>
        );
      },
    },
    {
      key: 'isAvailable',
      header: 'Presence',
      sortable: true,
      render: (d) => {
        void presenceTick;
        const evalStatus = evaluateAdminDriverStatus(d, {
          hasActiveOrder: activeOrderDriverIds.has(d.id),
        });
        const badgeVariant =
          evalStatus.presenceLabel === 'On Ride'
            ? 'warning'
            : evalStatus.presenceLabel === 'Online'
              ? 'success'
              : 'neutral';
        return (
          <Badge variant={badgeVariant} size="sm">
            {evalStatus.presenceLabel}
          </Badge>
        );
      },
    },
    {
      key: 'status',
      header: 'Account Status',
      sortable: true,
      render: (d) => {
        const evalStatus = evaluateAdminDriverStatus(d);
        const variant =
          evalStatus.accountStatusLabel === 'Blocked'
            ? 'danger'
            : evalStatus.accountStatusLabel === 'Pending Verification'
              ? 'warning'
              : 'info';
        return (
          <Badge variant={variant}>
            {evalStatus.accountStatusLabel}
          </Badge>
        );
      },
    },
  ];

  const selectedCoords = selectedDriver ? resolveDriverCoords(selectedDriver) : {};
  const selectedBrokerId = selectedDriver?.brokerId || selectedDriver?.broker_id || '';
  const selectedBrokerName =
    (selectedBrokerId && brokerNameMap.get(selectedBrokerId)) ||
    selectedDriver?.brokerName ||
    selectedDriver?.broker_name;

  return (
    <div className="space-y-6">
      <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-4">
        <div>
          <div className="flex items-center gap-2">
            <Truck className="w-6 h-6 text-cyan-400" />
            <h2 className="text-2xl font-black text-white">Fleet Drivers Registry</h2>
          </div>
          <p className="text-xs text-slate-400 mt-1">
            Create driver Auth accounts, configure canonical vehicles, assign brokers, and monitor live GPS.
          </p>
        </div>

        <div className="flex items-center gap-3 flex-wrap">
          <CsvExportButton dataset="drivers" />
          <div className="text-xs text-slate-400 bg-slate-900 px-3.5 py-2 rounded-xl border border-slate-800">
            <span>
              Online:{' '}
              <strong className="text-emerald-400">
                {
                  drivers.filter(
                    (d) =>
                      evaluateAdminDriverStatus(d, {
                        hasActiveOrder: activeOrderDriverIds.has(d.id),
                      }).presenceLabel === 'Online'
                  ).length
                }
              </strong>{' '}
              • On Ride:{' '}
              <strong className="text-amber-400">
                {
                  drivers.filter(
                    (d) =>
                      evaluateAdminDriverStatus(d, {
                        hasActiveOrder: activeOrderDriverIds.has(d.id),
                      }).presenceLabel === 'On Ride'
                  ).length
                }
              </strong>{' '}
              / {drivers.length}
            </span>
          </div>

          <button
            onClick={() => {
              resetCreateForm();
              setIsCreateOpen(true);
            }}
            className="flex items-center gap-2 px-4 py-2.5 rounded-xl bg-gradient-to-r from-cyan-600 to-sky-500 hover:from-cyan-500 hover:to-sky-400 text-white text-xs font-bold shadow-lg shadow-cyan-500/20 transition-all"
          >
            <Plus className="w-4 h-4" />
            Create Driver Account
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
        data={drivers}
        columns={columns}
        searchPlaceholder="Search drivers by name, email, phone, vehicle type, plate..."
        searchFields={['name', 'fullName', 'email', 'phone', 'vehicleNumber', 'vehicleType', 'id']}
        loading={loading}
        emptyMessage="No drivers found in Firestore 'Driver' collection"
        actions={(d) => (
          <div className="flex items-center gap-1">
            <button
              onClick={() => handleOpenInspect(d)}
              title="View Driver Profile"
              className="p-1.5 rounded-lg bg-slate-800 hover:bg-slate-700 text-slate-300 transition-colors"
            >
              <Eye className="w-4 h-4 text-cyan-400" />
            </button>
            <button
              onClick={() => handleOpenEdit(d)}
              title="Edit Driver Profile"
              className="p-1.5 rounded-lg bg-slate-800 hover:bg-slate-700 text-slate-300 transition-colors"
            >
              <Pencil className="w-4 h-4 text-sky-400" />
            </button>
            <button
              onClick={() => {
                setSelectedDriver(d);
                setResetNewPwd('');
                setResetGeneratePwd(true);
                setErrorMsg(null);
                setIsResetPwdOpen(true);
              }}
              title="Reset Driver Password"
              className="p-1.5 rounded-lg bg-slate-800 hover:bg-slate-700 text-slate-300 transition-colors"
            >
              <KeyRound className="w-4 h-4 text-amber-400" />
            </button>
            <button
              onClick={() => handleToggleBlock(d)}
              disabled={actionLoading}
              title={d.status === 'blocked' ? 'Activate Driver' : 'Deactivate / Block Driver'}
              className={`p-1.5 rounded-lg transition-colors ${
                d.status === 'blocked'
                  ? 'bg-emerald-500/20 text-emerald-400 hover:bg-emerald-500/30'
                  : 'bg-amber-500/20 text-amber-400 hover:bg-amber-500/30'
              }`}
            >
              {d.status === 'blocked' ? (
                <CheckCircle2 className="w-4 h-4" />
              ) : (
                <Ban className="w-4 h-4" />
              )}
            </button>
            <button
              onClick={() => {
                setSelectedDriver(d);
                setForceDelete(false);
                setErrorMsg(null);
                setIsDeleteModalOpen(true);
              }}
              title="Delete Driver"
              className="p-1.5 rounded-lg bg-rose-500/20 hover:bg-rose-500/30 text-rose-400 transition-colors"
            >
              <Trash2 className="w-4 h-4" />
            </button>
          </div>
        )}
      />

      {/* ─── Create Driver Modal ───────────────────────────────────────────── */}
      <Modal
        isOpen={isCreateOpen}
        onClose={() => setIsCreateOpen(false)}
        title="Create New Driver Account"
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
                Driver Full Name *
              </label>
              <input
                type="text"
                required
                value={createName}
                onChange={(e) => setCreateName(e.target.value)}
                placeholder="e.g. Muhammad Bilal"
                className="w-full px-3.5 py-2 bg-slate-950 border border-slate-700 rounded-xl text-xs text-white focus:outline-none focus:border-cyan-500"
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
                placeholder="driver@trucklink.pk"
                className="w-full px-3.5 py-2 bg-slate-950 border border-slate-700 rounded-xl text-xs text-white focus:outline-none focus:border-cyan-500"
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
                className="w-full px-3.5 py-2 bg-slate-950 border border-slate-700 rounded-xl text-xs text-white focus:outline-none focus:border-cyan-500"
              />
            </div>

            <div>
              <label className="block text-xs font-semibold text-slate-400 mb-1">
                Assigned Broker (Optional)
              </label>
              <select
                value={createBrokerId}
                onChange={(e) => setCreateBrokerId(e.target.value)}
                className="w-full px-3.5 py-2 bg-slate-950 border border-slate-700 rounded-xl text-xs text-white focus:outline-none focus:border-cyan-500"
              >
                <option value="">Independent / Unassigned</option>
                {brokers
                  .filter((b) => b.status !== 'blocked')
                  .map((b) => (
                    <option key={b.id} value={b.id}>
                      {b.companyName || b.name} ({b.email})
                    </option>
                  ))}
              </select>
            </div>

            <div>
              <label className="block text-xs font-semibold text-slate-400 mb-1">
                Vehicle Type *
              </label>
              <select
                value={createVehicleType}
                onChange={(e) => setCreateVehicleType(e.target.value as CanonicalVehicleType)}
                className="w-full px-3.5 py-2 bg-slate-950 border border-slate-700 rounded-xl text-xs text-white focus:outline-none focus:border-cyan-500"
              >
                {CANONICAL_VEHICLE_TYPES.map((vt) => (
                  <option key={vt} value={vt}>
                    {vt}
                  </option>
                ))}
              </select>
            </div>

            <div>
              <label className="block text-xs font-semibold text-slate-400 mb-1">
                Vehicle Registration No. *
              </label>
              <input
                type="text"
                required
                value={createVehicleNumber}
                onChange={(e) => setCreateVehicleNumber(e.target.value)}
                placeholder="e.g. LES-4421"
                className="w-full px-3.5 py-2 bg-slate-950 border border-slate-700 rounded-xl text-xs text-white uppercase focus:outline-none focus:border-cyan-500"
              />
            </div>

            <div>
              <label className="block text-xs font-semibold text-slate-400 mb-1">
                CNIC (Optional)
              </label>
              <input
                type="text"
                value={createCnic}
                onChange={(e) => setCreateCnic(e.target.value)}
                placeholder="35202-1234567-1"
                className="w-full px-3.5 py-2 bg-slate-950 border border-slate-700 rounded-xl text-xs text-white focus:outline-none focus:border-cyan-500"
              />
            </div>

            <div>
              <label className="block text-xs font-semibold text-slate-400 mb-1">
                License No. (Optional)
              </label>
              <input
                type="text"
                value={createLicense}
                onChange={(e) => setCreateLicense(e.target.value)}
                placeholder="LTV / HTV License"
                className="w-full px-3.5 py-2 bg-slate-950 border border-slate-700 rounded-xl text-xs text-white focus:outline-none focus:border-cyan-500"
              />
            </div>
          </div>

          <div className="p-4 rounded-xl bg-slate-950/70 border border-slate-800 space-y-3">
            <div className="flex items-center justify-between">
              <span className="text-xs font-semibold text-slate-200">Initial Login Password</span>
              <label className="flex items-center gap-2 text-xs text-sky-300 cursor-pointer">
                <input
                  type="checkbox"
                  checked={generatePassword}
                  onChange={(e) => setGeneratePassword(e.target.checked)}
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
                className="w-full px-3.5 py-2 bg-slate-900 border border-slate-700 rounded-xl text-xs text-white focus:outline-none focus:border-cyan-500"
              />
            )}

            <div className="grid grid-cols-1 sm:grid-cols-2 gap-2 pt-1">
              <label className="flex items-center gap-2 text-xs text-slate-300 cursor-pointer">
                <input
                  type="checkbox"
                  checked={autoVerifyEmail}
                  onChange={(e) => setAutoVerifyEmail(e.target.checked)}
                />
                Auto-verify email (skip inbox verification)
              </label>

              <label className="flex items-center gap-2 text-xs text-slate-300 cursor-pointer">
                <input
                  type="checkbox"
                  checked={createVehicleAvailable}
                  onChange={(e) => setCreateVehicleAvailable(e.target.checked)}
                />
                Vehicle initially available (online)
              </label>
            </div>
          </div>

          <p className="text-[11px] text-slate-400">
            Note: No fake GPS coordinates are assigned. Live GPS is captured automatically from the driver device upon login.
          </p>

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
              className="px-5 py-2 bg-cyan-600 hover:bg-cyan-500 text-white rounded-xl text-xs font-bold disabled:opacity-60"
            >
              {actionLoading ? 'Creating Account...' : 'Create Driver Account'}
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
                  <span className="text-slate-500 block">Driver ID (UID)</span>
                  <span className="font-mono text-cyan-300">{createdCredentials.uid}</span>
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
                className="px-5 py-2 bg-cyan-600 hover:bg-cyan-500 text-white rounded-xl text-xs font-bold"
              >
                Done
              </button>
            </div>
          </div>
        )}
      </Modal>

      {/* ─── Edit Driver Modal ─────────────────────────────────────────────── */}
      <Modal
        isOpen={isEditOpen}
        onClose={() => setIsEditOpen(false)}
        title="Edit Driver & Vehicle Assignment"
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
              <label className="block text-xs font-semibold text-slate-400 mb-1">Full Name *</label>
              <input
                type="text"
                required
                value={editName}
                onChange={(e) => setEditName(e.target.value)}
                className="w-full px-3.5 py-2 bg-slate-950 border border-slate-700 rounded-xl text-xs text-white focus:outline-none focus:border-cyan-500"
              />
            </div>

            <div>
              <label className="block text-xs font-semibold text-slate-400 mb-1">Phone *</label>
              <input
                type="text"
                required
                value={editPhone}
                onChange={(e) => setEditPhone(e.target.value)}
                className="w-full px-3.5 py-2 bg-slate-950 border border-slate-700 rounded-xl text-xs text-white focus:outline-none focus:border-cyan-500"
              />
            </div>

            <div>
              <label className="block text-xs font-semibold text-slate-400 mb-1">Vehicle Type *</label>
              <select
                value={editVehicleType}
                onChange={(e) => setEditVehicleType(e.target.value as CanonicalVehicleType)}
                className="w-full px-3.5 py-2 bg-slate-950 border border-slate-700 rounded-xl text-xs text-white focus:outline-none focus:border-cyan-500"
              >
                {CANONICAL_VEHICLE_TYPES.map((vt) => (
                  <option key={vt} value={vt}>
                    {vt}
                  </option>
                ))}
              </select>
            </div>

            <div>
              <label className="block text-xs font-semibold text-slate-400 mb-1">
                Vehicle Registration No. *
              </label>
              <input
                type="text"
                required
                value={editVehicleNumber}
                onChange={(e) => setEditVehicleNumber(e.target.value)}
                className="w-full px-3.5 py-2 bg-slate-950 border border-slate-700 rounded-xl text-xs text-white uppercase focus:outline-none focus:border-cyan-500"
              />
            </div>

            <div>
              <label className="block text-xs font-semibold text-slate-400 mb-1">Assigned Broker</label>
              <select
                value={editBrokerId}
                onChange={(e) => setEditBrokerId(e.target.value)}
                className="w-full px-3.5 py-2 bg-slate-950 border border-slate-700 rounded-xl text-xs text-white focus:outline-none focus:border-cyan-500"
              >
                <option value="">Independent / Unassigned</option>
                {brokers.map((b) => (
                  <option key={b.id} value={b.id}>
                    {b.companyName || b.name} ({b.email})
                  </option>
                ))}
              </select>
            </div>

            <div>
              <label className="block text-xs font-semibold text-slate-400 mb-1">Account Status</label>
              <select
                value={editStatus}
                onChange={(e) => setEditStatus(e.target.value as any)}
                className="w-full px-3.5 py-2 bg-slate-950 border border-slate-700 rounded-xl text-xs text-white focus:outline-none focus:border-cyan-500"
              >
                <option value="active">Active</option>
                <option value="offline">Offline</option>
                <option value="blocked">Deactivated / Blocked</option>
              </select>
            </div>

            <div className="sm:col-span-2">
              <label className="flex items-center gap-2 text-xs text-slate-300 cursor-pointer">
                <input
                  type="checkbox"
                  checked={editVehicleAvailable}
                  onChange={(e) => setEditVehicleAvailable(e.target.checked)}
                />
                Vehicle available for dispatch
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
        title="Reset Driver Password"
        maxWidth="md"
      >
        <form onSubmit={handleResetPasswordSubmit} className="space-y-4">
          {errorMsg && (
            <div className="p-3 rounded-xl bg-rose-500/15 border border-rose-500/30 text-xs text-rose-300">
              {errorMsg}
            </div>
          )}

          <p className="text-xs text-slate-300">
            Resetting password for <strong className="text-white">{selectedDriver?.name}</strong> (
            <span className="font-mono text-cyan-400">{selectedDriver?.email}</span>).
          </p>

          <label className="flex items-center gap-2 text-xs text-sky-300 cursor-pointer">
            <input
              type="checkbox"
              checked={resetGeneratePwd}
              onChange={(e) => setResetGeneratePwd(e.target.checked)}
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

      {/* ─── Driver Profile Inspection Modal ───────────────────────────────── */}
      <Modal
        isOpen={isDetailOpen}
        onClose={() => setIsDetailOpen(false)}
        title="Driver & Vehicle Profile"
        maxWidth="lg"
      >
        {selectedDriver && (() => {
          const evalStatus = evaluateAdminDriverStatus(selectedDriver, {
            authEmailVerified: inspectedAuthStatus?.emailVerified,
            hasActiveOrder: activeOrderDriverIds.has(selectedDriver.id),
          });
          const brokerObj = selectedBrokerId ? brokerMap.get(selectedBrokerId) : undefined;
          const brokerNet = evaluateBrokerNetworkStatus(brokerObj);

          return (
          <div className="space-y-6">
            {/* A. Basic Information */}
            <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-4 pb-4 border-b border-slate-800">
              <div className="flex items-center gap-4">
                <div className="w-16 h-16 rounded-2xl bg-cyan-500/10 border border-cyan-500/30 flex items-center justify-center font-bold text-2xl text-cyan-400 shrink-0">
                  <Truck className="w-8 h-8" />
                </div>
                <div>
                  <h4 className="text-lg font-bold text-white">
                    {selectedDriver.name || selectedDriver.fullName || 'Fleet Driver'}
                  </h4>
                  <p className="text-xs font-mono text-cyan-400">
                    Driver ID: {selectedDriver.id}
                  </p>
                  <div className="mt-1.5 flex flex-wrap items-center gap-2">
                    <Badge
                      variant={
                        evalStatus.accountStatusLabel === 'Blocked'
                          ? 'danger'
                          : evalStatus.accountStatusLabel === 'Pending Verification'
                            ? 'warning'
                            : 'info'
                      }
                    >
                      Account: {evalStatus.accountStatusLabel}
                    </Badge>
                    <Badge
                      variant={
                        evalStatus.presenceLabel === 'On Ride'
                          ? 'warning'
                          : evalStatus.presenceLabel === 'Online'
                            ? 'success'
                            : 'neutral'
                      }
                    >
                      Presence: {evalStatus.presenceLabel}
                    </Badge>
                  </div>
                </div>
              </div>
            </div>

            <div className="grid grid-cols-1 sm:grid-cols-2 gap-4 text-xs">
              <div className="p-3.5 rounded-xl bg-slate-950/60 border border-slate-800">
                <span className="text-slate-500 font-semibold uppercase flex items-center gap-1.5 mb-1">
                  <Mail className="w-3.5 h-3.5 text-slate-400" /> Email
                </span>
                <p className="text-slate-200 font-medium">{selectedDriver.email || '—'}</p>
              </div>

              <div className="p-3.5 rounded-xl bg-slate-950/60 border border-slate-800">
                <span className="text-slate-500 font-semibold uppercase flex items-center gap-1.5 mb-1">
                  <Phone className="w-3.5 h-3.5 text-slate-400" /> Phone Number
                </span>
                <p className="text-slate-200 font-medium">{selectedDriver.phone || '—'}</p>
              </div>

              {/* B. Onboarding Section */}
              <div className="p-3.5 rounded-xl bg-slate-950/60 border border-slate-800 space-y-1">
                <span className="text-slate-500 font-semibold uppercase flex items-center gap-1.5">
                  <Car className="w-3.5 h-3.5 text-slate-400" /> Onboarding & Vehicle
                </span>
                <div>
                  <Badge variant={evalStatus.isOnboarded ? 'success' : 'warning'} size="sm">
                    {evalStatus.onboardingLabel}
                  </Badge>
                </div>
                <p className="text-slate-200 font-medium pt-0.5">
                  Type: {evalStatus.vehicleTypeLabel} • Reg: {evalStatus.vehicleNumberLabel}
                </p>
              </div>

              {/* C. Broker Network Section (Broker info ONLY) */}
              <div className="p-3.5 rounded-xl bg-slate-950/60 border border-slate-800 space-y-1">
                <span className="text-slate-500 font-semibold uppercase flex items-center gap-1.5">
                  <Building className="w-3.5 h-3.5 text-slate-400" /> Broker Network
                </span>
                {selectedBrokerId ? (
                  <>
                    <p className="text-purple-300 font-medium">
                      {selectedBrokerName || 'Broker'}
                    </p>
                    <div>
                      <Badge variant={brokerNet.variant} size="sm">
                        {brokerNet.label}
                      </Badge>
                    </div>
                  </>
                ) : (
                  <p className="text-slate-400">Unassigned</p>
                )}
              </div>

              {/* D. Verification Section (All Driver & Broker approval details) */}
              <div className="p-3.5 rounded-xl bg-slate-950/60 border border-slate-800 sm:col-span-2 space-y-1">
                <span className="text-slate-500 font-semibold uppercase flex items-center gap-1.5">
                  <CheckCircle2 className="w-3.5 h-3.5 text-slate-400" /> Verification & Approvals
                </span>
                <div>
                  <Badge
                    variant={evalStatus.verificationLabel === 'Verified' ? 'success' : 'warning'}
                    size="sm"
                  >
                    {evalStatus.verificationLabel}
                  </Badge>
                </div>
              </div>

              <div className="p-3.5 rounded-xl bg-slate-950/60 border border-slate-800">
                <span className="text-slate-500 font-semibold uppercase flex items-center gap-1.5 mb-1">
                  <CreditCard className="w-3.5 h-3.5 text-slate-400" /> CNIC / ID Number
                </span>
                <p className="text-slate-200 font-medium">{selectedDriver.cnic || 'Not registered'}</p>
              </div>

              <div className="p-3.5 rounded-xl bg-slate-950/60 border border-slate-800">
                <span className="text-slate-500 font-semibold uppercase flex items-center gap-1.5 mb-1">
                  <FileBadge className="w-3.5 h-3.5 text-slate-400" /> Driving License & Rating
                </span>
                <div className="flex items-center justify-between">
                  <p className="text-slate-200 font-medium">
                    {selectedDriver.licenseNumber || 'Not registered'}
                  </p>
                  <span className="flex items-center gap-1 text-amber-400 font-bold">
                    <Star className="w-3.5 h-3.5 fill-amber-400" />
                    {selectedDriver.rating ? Number(selectedDriver.rating).toFixed(1) : '0.0'}
                  </span>
                </div>
              </div>

              <div className="p-3.5 rounded-xl bg-slate-950/60 border border-slate-800 sm:col-span-2">
                <span className="text-slate-500 font-semibold uppercase flex items-center gap-1.5 mb-1">
                  <MapPin className="w-3.5 h-3.5 text-slate-400" /> Live Device GPS Location
                </span>
                <p className="text-slate-200 font-medium">
                  {selectedCoords.lat !== undefined && selectedCoords.lng !== undefined
                    ? `Lat: ${selectedCoords.lat.toFixed(6)}, Lng: ${selectedCoords.lng.toFixed(6)}`
                    : 'Awaiting live GPS from driver app (no coordinates fabricated)'}
                </p>
              </div>
            </div>

            <div className="pt-4 border-t border-slate-800 flex justify-between gap-3">
              <button
                onClick={() => {
                  setIsDetailOpen(false);
                  handleOpenEdit(selectedDriver);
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
          );
        })()}
      </Modal>

      {/* ─── Delete Confirmation Modal ──────────────────────────────────────── */}
      <Modal
        isOpen={isDeleteModalOpen}
        onClose={() => setIsDeleteModalOpen(false)}
        title="Delete Driver Account"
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
                Force delete driver account anyway (historical trips are preserved)
              </label>
            </div>
          )}

          <p className="text-sm text-slate-300">
            Are you sure you want to permanently delete driver{' '}
            <strong className="text-white">{selectedDriver?.name || selectedDriver?.phone}</strong>?
            Their Firebase Auth account and broker network link will be removed, while historical orders and reviews are preserved.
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
