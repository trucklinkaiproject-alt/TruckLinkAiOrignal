import { initializeApp } from 'firebase/app';
import { getAuth } from 'firebase/auth';
import { getFirestore } from 'firebase/firestore';
import { getFunctions } from 'firebase/functions';

// Public Firebase Web client configuration for trucklink-ai-orignal
// (Same public web config as TruckLinkAiOrignal/lib/Core/Constants/firebase_options.dart).
// Allows Vite environment variable overrides while preventing blank crashes on Vercel
// if VITE_FIREBASE_* env vars are not configured in the hosting dashboard.
const DEFAULT_PUBLIC_FIREBASE_CONFIG = {
  apiKey: 'AIzaSyActpi6mWY1fd7bDPrh3ALSuh1cB9N4uxI',
  authDomain: 'trucklink-ai-orignal.firebaseapp.com',
  projectId: 'trucklink-ai-orignal',
  storageBucket: 'trucklink-ai-orignal.firebasestorage.app',
  messagingSenderId: '848099422906',
  appId: '1:848099422906:web:a0fbf7518c75a12a060883',
  measurementId: 'G-Z9R9W65TQN',
};

const firebaseConfig = {
  apiKey: import.meta.env.VITE_FIREBASE_API_KEY || DEFAULT_PUBLIC_FIREBASE_CONFIG.apiKey,
  authDomain: import.meta.env.VITE_FIREBASE_AUTH_DOMAIN || DEFAULT_PUBLIC_FIREBASE_CONFIG.authDomain,
  projectId: import.meta.env.VITE_FIREBASE_PROJECT_ID || DEFAULT_PUBLIC_FIREBASE_CONFIG.projectId,
  storageBucket:
    import.meta.env.VITE_FIREBASE_STORAGE_BUCKET || DEFAULT_PUBLIC_FIREBASE_CONFIG.storageBucket,
  messagingSenderId:
    import.meta.env.VITE_FIREBASE_MESSAGING_SENDER_ID ||
    DEFAULT_PUBLIC_FIREBASE_CONFIG.messagingSenderId,
  appId: import.meta.env.VITE_FIREBASE_APP_ID || DEFAULT_PUBLIC_FIREBASE_CONFIG.appId,
  measurementId:
    import.meta.env.VITE_FIREBASE_MEASUREMENT_ID || DEFAULT_PUBLIC_FIREBASE_CONFIG.measurementId,
};

const app = initializeApp(firebaseConfig);
export const auth = getAuth(app);
export const db = getFirestore(app);
export const functions = getFunctions(app);
