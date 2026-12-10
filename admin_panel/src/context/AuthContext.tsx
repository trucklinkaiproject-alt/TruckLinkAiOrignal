import React, { createContext, useCallback, useContext, useEffect, useRef, useState } from 'react';
import {
  User as FirebaseUser,
  onAuthStateChanged,
  signInWithEmailAndPassword,
  signOut as firebaseSignOut
} from 'firebase/auth';
import { doc, getDoc } from 'firebase/firestore';
import { auth, db } from '../services/firebase';
import { resetSharedListeners } from '../services/sharedListener';
import { AdminUser } from '../types/models';

interface AuthContextType {
  currentUser: FirebaseUser | null;
  adminProfile: AdminUser | null;
  isAdmin: boolean;
  loading: boolean;
  authError: string | null;
  /** The admin check could not be completed (Firebase unreachable or out of quota). Access stays refused. */
  adminCheckFailed: boolean;
  retryAdminCheck: () => Promise<void>;
  login: (email: string, password: string) => Promise<void>;
  logout: () => Promise<void>;
}

const AuthContext = createContext<AuthContextType | undefined>(undefined);

export const AuthProvider: React.FC<{ children: React.ReactNode }> = ({ children }) => {
  const [currentUser, setCurrentUser] = useState<FirebaseUser | null>(null);
  const [adminProfile, setAdminProfile] = useState<AdminUser | null>(null);
  const [isAdmin, setIsAdmin] = useState<boolean>(false);
  const [loading, setLoading] = useState<boolean>(true);
  const [authError, setAuthError] = useState<string | null>(null);
  const [adminCheckFailed, setAdminCheckFailed] = useState<boolean>(false);
  const lastUid = useRef<string | null>(null);

  const verifyAdminUser = useCallback(async (user: FirebaseUser | null) => {
    setAdminCheckFailed(false);
    if (!user) {
      setCurrentUser(null);
      setAdminProfile(null);
      setIsAdmin(false);
      setAuthError(null);
      return false;
    }

    try {
      // Force-refresh token to pick up latest custom claims
      const idTokenResult = await user.getIdTokenResult(true);
      const hasAdminClaim = idTokenResult.claims['admin'] === true;

      if (!hasAdminClaim) {
        setCurrentUser(user);
        setAdminProfile(null);
        setIsAdmin(false);
        setAuthError('Account does not have the admin custom claim on Firebase Auth.');
        return false;
      }

      const adminDocRef = doc(db, 'Admins', user.uid);
      const adminSnap = await getDoc(adminDocRef);

      if (!adminSnap.exists()) {
        setCurrentUser(user);
        setAdminProfile(null);
        setIsAdmin(false);
        setAuthError(`No document found at Admins/${user.uid}.`);
        return false;
      }

      const data = adminSnap.data() as AdminUser;
      if (data.status === 'suspended') {
        setCurrentUser(user);
        setAdminProfile(null);
        setIsAdmin(false);
        setAuthError('Administrator account is suspended.');
        return false;
      }

      setCurrentUser(user);
      setAdminProfile({ ...data, uid: user.uid });
      setIsAdmin(true);
      setAuthError(null);
      return true;
    } catch (error: any) {
      console.error('Error verifying admin permissions:', error);
      setCurrentUser(user);
      setAdminProfile(null);
      setIsAdmin(false);
      // Firestore reports an exhausted daily quota as either of these codes.
      if (error?.code === 'resource-exhausted' || error?.code === 'unavailable') {
        setAdminCheckFailed(true);
        setAuthError(
          "Firebase's free daily limit may be used up (it resets around 12-1 PM Pakistan time), or the internet connection is down."
        );
      } else {
        setAuthError(error?.message || 'Failed to verify admin permissions.');
      }
      return false;
    }
  }, []);

  useEffect(() => {
    const unsubscribe = onAuthStateChanged(auth, async (user) => {
      // Signed out or switched account: close live listeners and drop loaded data.
      const uid = user?.uid ?? null;
      if (lastUid.current !== null && lastUid.current !== uid) resetSharedListeners();
      lastUid.current = uid;

      setLoading(true);
      await verifyAdminUser(user);
      setLoading(false);
    });

    return () => unsubscribe();
  }, [verifyAdminUser]);

  const login = async (email: string, password: string) => {
    setLoading(true);
    try {
      const cred = await signInWithEmailAndPassword(auth, email, password);
      await verifyAdminUser(cred.user);
    } finally {
      setLoading(false);
    }
  };

  const retryAdminCheck = async () => {
    setLoading(true);
    try {
      await verifyAdminUser(auth.currentUser);
    } finally {
      setLoading(false);
    }
  };

  const logout = async () => {
    await firebaseSignOut(auth);
    setCurrentUser(null);
    setAdminProfile(null);
    setIsAdmin(false);
    setAuthError(null);
  };

  return (
    <AuthContext.Provider
      value={{
        currentUser,
        adminProfile,
        isAdmin,
        loading,
        authError,
        adminCheckFailed,
        retryAdminCheck,
        login,
        logout,
      }}
    >
      {children}
    </AuthContext.Provider>
  );
};

export const useAuth = () => {
  const context = useContext(AuthContext);
  if (!context) {
    throw new Error('useAuth must be used within an AuthProvider');
  }
  return context;
};
