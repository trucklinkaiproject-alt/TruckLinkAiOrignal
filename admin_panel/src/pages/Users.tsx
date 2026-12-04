import React, { useEffect, useState } from 'react';
import { DataTable, Column } from '../components/common/DataTable';
import { Badge } from '../components/common/Badge';
import { Modal } from '../components/common/Modal';
import {
  subscribeUsers,
  updateUserStatus,
  deleteUserDoc
} from '../services/firestoreService';
import { UserProfile } from '../types/models';
import { useAuth } from '../context/AuthContext';
import { adminApiService } from '../services/adminApiService';
import { Users as UsersIcon, Ban, CheckCircle, Trash2, Eye, ShieldAlert, Phone, Mail, MapPin, Plus, Copy, Check } from 'lucide-react';

export const Users: React.FC = () => {
  const [users, setUsers] = useState<UserProfile[]>([]);
  const [loading, setLoading] = useState(true);
  const [selectedUser, setSelectedUser] = useState<UserProfile | null>(null);
  const [isDetailOpen, setIsDetailOpen] = useState(false);
  const [isDeleteModalOpen, setIsDeleteModalOpen] = useState(false);
  const [isCreateOpen, setIsCreateOpen] = useState(false);
  const [actionLoading, setActionLoading] = useState(false);

  const [shipperName, setShipperName] = useState('');
  const [shipperEmail, setShipperEmail] = useState('');
  const [shipperPhone, setShipperPhone] = useState('');
  const [shipperPassword, setShipperPassword] = useState('');
  const [generatePwd, setGeneratePwd] = useState(true);
  const [createError, setCreateError] = useState<string | null>(null);
  const [createdBanner, setCreatedBanner] = useState<{ message: string; tempPassword?: string | null } | null>(null);
  const [copiedPwd, setCopiedPwd] = useState(false);

  const { adminProfile, currentUser } = useAuth();
  const adminEmail = currentUser?.email || adminProfile?.email || 'admin@trucklink.ai';
  const adminId = currentUser?.uid || adminProfile?.uid || 'admin';

  useEffect(() => {
    const unsub = subscribeUsers((data) => {
      setUsers(data);
      setLoading(false);
    });
    return () => unsub();
  }, []);

  const handleToggleBlock = async (user: UserProfile) => {
    const newStatus = user.status === 'blocked' ? 'active' : 'blocked';
    setActionLoading(true);
    try {
      await updateUserStatus(user.id, newStatus, adminId, adminEmail);
    } catch (err) {
      console.error('Failed to update status:', err);
    } finally {
      setActionLoading(false);
    }
  };

  const handleDelete = async () => {
    if (!selectedUser) return;
    setActionLoading(true);
    try {
      await deleteUserDoc(selectedUser.id, adminId, adminEmail);
      setIsDeleteModalOpen(false);
      setSelectedUser(null);
    } catch (err) {
      console.error('Failed to delete user:', err);
    } finally {
      setActionLoading(false);
    }
  };

  const handleCreateShipper = async (e: React.FormEvent) => {
    e.preventDefault();
    setCreateError(null);
    if (!shipperName.trim() || !shipperEmail.trim() || !shipperPhone.trim()) {
      setCreateError('Full name, email, and phone number are required.');
      return;
    }
    if (!generatePwd && shipperPassword.length < 8) {
      setCreateError('Password must be at least 8 characters.');
      return;
    }
    setActionLoading(true);
    try {
      const res = await adminApiService.createShipper({
        name: shipperName.trim(),
        email: shipperEmail.trim().toLowerCase(),
        phone: shipperPhone.trim(),
        password: generatePwd ? undefined : shipperPassword,
        generate_password: generatePwd,
      });
      setCreatedBanner({ message: res.message, tempPassword: res.temporary_password });
      setIsCreateOpen(false);
      setShipperName('');
      setShipperEmail('');
      setShipperPhone('');
      setShipperPassword('');
    } catch (err: any) {
      setCreateError(err?.message || 'Failed to create Shipper account.');
    } finally {
      setActionLoading(false);
    }
  };

  const columns: Column<UserProfile>[] = [
    {
      key: 'name',
      header: 'User',
      sortable: true,
      render: (u) => (
        <div className="flex items-center gap-3">
          <div className="w-9 h-9 rounded-xl bg-slate-800 border border-slate-700 flex items-center justify-center font-bold text-sky-400 overflow-hidden">
            {u.profileImage || u.profilePicUrl ? (
              <img src={u.profileImage || u.profilePicUrl} alt={u.name || 'User'} className="w-full h-full object-cover" />
            ) : (
              (u.name || u.fullName || 'U').charAt(0).toUpperCase()
            )}
          </div>
          <div>
            <p className="font-semibold text-white">{u.name || u.fullName || 'Unnamed User'}</p>
            <p className="text-xs text-slate-400 font-mono">{u.id.substring(0, 10)}...</p>
          </div>
        </div>
      ),
    },
    {
      key: 'email',
      header: 'Contact Email',
      sortable: true,
      render: (u) => u.email || '—',
    },
    {
      key: 'phone',
      header: 'Phone',
      render: (u) => u.phone || u.phoneNumber || '—',
    },
    {
      key: 'role',
      header: 'Role',
      render: (u) => (
        <span className="text-xs font-semibold uppercase tracking-wider text-slate-300">
          {u.role || 'User'}
        </span>
      ),
    },
    {
      key: 'status',
      header: 'Status',
      sortable: true,
      render: (u) => (
        <Badge variant={u.status === 'blocked' ? 'danger' : 'success'}>
          {u.status === 'blocked' ? 'Blocked' : 'Active'}
        </Badge>
      ),
    },
  ];

  return (
    <div className="space-y-6">
      {/* Page Heading */}
      <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-4">
        <div>
          <div className="flex items-center gap-2">
            <UsersIcon className="w-6 h-6 text-sky-400" />
            <h2 className="text-2xl font-black text-white">Users & Customers</h2>
          </div>
          <p className="text-xs text-slate-400 mt-1">
            Manage registered users, view active load requests, and regulate platform access.
          </p>
        </div>

        <div className="flex items-center gap-3">
          <div className="flex items-center gap-2 text-xs text-slate-400 bg-slate-900 px-3.5 py-2 rounded-xl border border-slate-800">
            <span className="w-2 h-2 rounded-full bg-emerald-400 animate-pulse" />
            <span>Total Users: <strong className="text-white">{users.length}</strong></span>
          </div>
          <button
            onClick={() => {
              setCreateError(null);
              setIsCreateOpen(true);
            }}
            className="flex items-center gap-2 px-4 py-2 bg-sky-600 hover:bg-sky-500 text-white rounded-xl text-xs font-bold transition-colors shadow-lg shadow-sky-900/30"
          >
            <Plus className="w-4 h-4" />
            Create Shipper
          </button>
        </div>
      </div>

      {createdBanner && (
        <div className="p-4 rounded-xl bg-emerald-500/10 border border-emerald-500/30 flex items-center justify-between gap-3">
          <div className="text-xs text-emerald-200 space-y-1">
            <p className="font-bold">{createdBanner.message}</p>
            {createdBanner.tempPassword && (
              <div className="flex items-center gap-2">
                <span>Temporary Password:</span>
                <code className="px-2 py-0.5 rounded bg-slate-900 text-emerald-300 font-mono">
                  {createdBanner.tempPassword}
                </code>
                <button
                  onClick={() => {
                    navigator.clipboard.writeText(createdBanner.tempPassword!);
                    setCopiedPwd(true);
                    setTimeout(() => setCopiedPwd(false), 2000);
                  }}
                  className="p-1 rounded bg-slate-800 hover:bg-slate-700 text-slate-300"
                  title="Copy Password"
                >
                  {copiedPwd ? <Check className="w-3.5 h-3.5 text-emerald-400" /> : <Copy className="w-3.5 h-3.5" />}
                </button>
              </div>
            )}
          </div>
          <button
            onClick={() => setCreatedBanner(null)}
            className="text-xs text-slate-400 hover:text-white"
          >
            Dismiss
          </button>
        </div>
      )}

      {/* Main Table */}
      <DataTable
        data={users}
        columns={columns}
        searchPlaceholder="Search users by name, email, phone, UID..."
        searchFields={['name', 'fullName', 'email', 'phone', 'phoneNumber', 'id']}
        loading={loading}
        emptyMessage="No users found in Firestore 'User' collection"
        actions={(u) => (
          <div className="flex items-center gap-1.5">
            <button
              onClick={() => {
                setSelectedUser(u);
                setIsDetailOpen(true);
              }}
              title="View Details"
              className="p-1.5 rounded-lg bg-slate-800 hover:bg-slate-700 text-slate-300 transition-colors"
            >
              <Eye className="w-4 h-4 text-sky-400" />
            </button>
            <button
              onClick={() => handleToggleBlock(u)}
              disabled={actionLoading}
              title={u.status === 'blocked' ? 'Unblock User' : 'Block User'}
              className={`p-1.5 rounded-lg transition-colors ${
                u.status === 'blocked'
                  ? 'bg-emerald-500/20 text-emerald-400 hover:bg-emerald-500/30'
                  : 'bg-amber-500/20 text-amber-400 hover:bg-amber-500/30'
              }`}
            >
              {u.status === 'blocked' ? (
                <CheckCircle className="w-4 h-4" />
              ) : (
                <Ban className="w-4 h-4" />
              )}
            </button>
            <button
              onClick={() => {
                setSelectedUser(u);
                setIsDeleteModalOpen(true);
              }}
              title="Delete Record"
              className="p-1.5 rounded-lg bg-rose-500/20 hover:bg-rose-500/30 text-rose-400 transition-colors"
            >
              <Trash2 className="w-4 h-4" />
            </button>
          </div>
        )}
      />

      {/* User Details Modal */}
      <Modal
        isOpen={isDetailOpen}
        onClose={() => setIsDetailOpen(false)}
        title="User Profile Details"
        maxWidth="lg"
      >
        {selectedUser && (
          <div className="space-y-6">
            <div className="flex items-center gap-4 pb-4 border-b border-slate-800">
              <div className="w-16 h-16 rounded-2xl bg-slate-800 border border-slate-700 flex items-center justify-center font-bold text-2xl text-sky-400 overflow-hidden">
                {selectedUser.profileImage || selectedUser.profilePicUrl ? (
                  <img src={selectedUser.profileImage || selectedUser.profilePicUrl} alt={selectedUser.name} className="w-full h-full object-cover" />
                ) : (
                  (selectedUser.name || 'U').charAt(0).toUpperCase()
                )}
              </div>
              <div>
                <h4 className="text-lg font-bold text-white">
                  {selectedUser.name || selectedUser.fullName || 'Unnamed User'}
                </h4>
                <p className="text-xs font-mono text-sky-400">UID: {selectedUser.id}</p>
                <div className="mt-1 flex items-center gap-2">
                  <Badge variant={selectedUser.status === 'blocked' ? 'danger' : 'success'}>
                    {selectedUser.status === 'blocked' ? 'Blocked' : 'Active'}
                  </Badge>
                  <span className="text-xs text-slate-400">Role: {selectedUser.role || 'User'}</span>
                </div>
              </div>
            </div>

            <div className="grid grid-cols-1 sm:grid-cols-2 gap-4 text-xs">
              <div className="p-3.5 rounded-xl bg-slate-950/60 border border-slate-800">
                <span className="text-slate-500 font-semibold uppercase flex items-center gap-1.5 mb-1">
                  <Mail className="w-3.5 h-3.5 text-slate-400" /> Email
                </span>
                <p className="text-slate-200 font-medium">{selectedUser.email || '—'}</p>
              </div>

              <div className="p-3.5 rounded-xl bg-slate-950/60 border border-slate-800">
                <span className="text-slate-500 font-semibold uppercase flex items-center gap-1.5 mb-1">
                  <Phone className="w-3.5 h-3.5 text-slate-400" /> Phone
                </span>
                <p className="text-slate-200 font-medium">{selectedUser.phone || selectedUser.phoneNumber || '—'}</p>
              </div>

              <div className="p-3.5 rounded-xl bg-slate-950/60 border border-slate-800 sm:col-span-2">
                <span className="text-slate-500 font-semibold uppercase flex items-center gap-1.5 mb-1">
                  <MapPin className="w-3.5 h-3.5 text-slate-400" /> Address / Location
                </span>
                <p className="text-slate-200 font-medium">{selectedUser.address || 'No registered street address'}</p>
              </div>
            </div>

            <div className="pt-4 border-t border-slate-800 flex justify-end gap-3">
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

      {/* Delete Confirmation Modal */}
      <Modal
        isOpen={isDeleteModalOpen}
        onClose={() => setIsDeleteModalOpen(false)}
        title="Confirm User Document Removal"
        maxWidth="md"
      >
        <div className="space-y-4">
          <div className="p-4 rounded-xl bg-rose-500/10 border border-rose-500/30 flex items-start gap-3">
            <ShieldAlert className="w-6 h-6 text-rose-400 shrink-0 mt-0.5" />
            <div>
              <h4 className="text-sm font-bold text-rose-200">Permanent Firestore Deletion</h4>
              <p className="text-xs text-rose-300/80 mt-1">
                Are you sure you want to delete the user document for{' '}
                <strong className="text-white">{selectedUser?.name || selectedUser?.email}</strong>? This will remove their record from Firestore.
              </p>
            </div>
          </div>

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

      {/* Create Shipper Modal */}
      <Modal
        isOpen={isCreateOpen}
        onClose={() => !actionLoading && setIsCreateOpen(false)}
        title="Create Shipper Account"
        maxWidth="lg"
      >
        <form onSubmit={handleCreateShipper} className="space-y-4">
          {createError && (
            <div className="p-3 rounded-xl bg-rose-500/10 border border-rose-500/30 text-xs text-rose-300">
              {createError}
            </div>
          )}
          <div>
            <label className="block text-xs font-semibold text-slate-300 mb-1">Full Name *</label>
            <input
              type="text"
              value={shipperName}
              onChange={(e) => setShipperName(e.target.value)}
              placeholder="e.g. Ali Khan"
              className="w-full px-3.5 py-2.5 bg-slate-900 border border-slate-700 rounded-xl text-sm text-white focus:outline-none focus:border-sky-500"
              required
            />
          </div>
          <div>
            <label className="block text-xs font-semibold text-slate-300 mb-1">Email Address *</label>
            <input
              type="email"
              value={shipperEmail}
              onChange={(e) => setShipperEmail(e.target.value)}
              placeholder="e.g. shipper@company.com"
              className="w-full px-3.5 py-2.5 bg-slate-900 border border-slate-700 rounded-xl text-sm text-white focus:outline-none focus:border-sky-500"
              required
            />
          </div>
          <div>
            <label className="block text-xs font-semibold text-slate-300 mb-1">Phone Number *</label>
            <input
              type="text"
              value={shipperPhone}
              onChange={(e) => setShipperPhone(e.target.value)}
              placeholder="e.g. +92 300 1234567"
              className="w-full px-3.5 py-2.5 bg-slate-900 border border-slate-700 rounded-xl text-sm text-white focus:outline-none focus:border-sky-500"
              required
            />
          </div>
          <label className="flex items-center gap-2 text-xs text-slate-300 cursor-pointer">
            <input
              type="checkbox"
              checked={generatePwd}
              onChange={(e) => setGeneratePwd(e.target.checked)}
              className="rounded border-slate-600 bg-slate-900 text-sky-500"
            />
            Auto-generate secure temporary password
          </label>
          {!generatePwd && (
            <div>
              <label className="block text-xs font-semibold text-slate-300 mb-1">Password (min 8 chars) *</label>
              <input
                type="password"
                value={shipperPassword}
                onChange={(e) => setShipperPassword(e.target.value)}
                placeholder="Minimum 8 characters"
                className="w-full px-3.5 py-2.5 bg-slate-900 border border-slate-700 rounded-xl text-sm text-white focus:outline-none focus:border-sky-500"
                required
              />
            </div>
          )}
          <div className="p-3 rounded-xl bg-sky-500/10 border border-sky-500/20 text-[11px] text-sky-300">
            Admin-created Shippers are marked email-verified immediately and can log in without email verification.
          </div>
          <div className="flex items-center justify-end gap-3 pt-2">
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
              className="px-4 py-2 bg-sky-600 hover:bg-sky-500 text-white rounded-xl text-xs font-bold transition-colors"
            >
              {actionLoading ? 'Creating...' : 'Create Shipper'}
            </button>
          </div>
        </form>
      </Modal>
    </div>
  );
};
