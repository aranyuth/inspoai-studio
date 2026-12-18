import { initializeApp } from 'firebase/app';
import { getAuth } from 'firebase/auth';
import { getAnalytics } from 'firebase/analytics';

const firebaseConfig = {
    apiKey: import.meta.env.VITE_FIREBASE_API_KEY,
    authDomain: import.meta.env.VITE_FIREBASE_AUTH_DOMAIN,
    projectId: import.meta.env.VITE_FIREBASE_PROJECT_ID,
    storageBucket: import.meta.env.VITE_FIREBASE_STORAGE_BUCKET,
    messagingSenderId: import.meta.env.VITE_FIREBASE_MESSAGING_SENDER_ID,
    appId: import.meta.env.VITE_FIREBASE_APP_ID,
    measurementId: "G-GY14XMWE1C"
};

const isFirebaseConfigured = Boolean(firebaseConfig.apiKey && firebaseConfig.projectId);

const createStubAuth = () => {
    const stub = {
        currentUser: null,
        onAuthStateChanged: (cb) => {
            if (typeof cb === 'function') cb(stub.currentUser);
            return () => {};
        },
        signOut: async () => {
            stub.currentUser = null;
        },
    };
    return stub;
};

let app = null;
let auth = createStubAuth();
let analytics = null;

if (isFirebaseConfigured) {
    try {
        app = initializeApp(firebaseConfig);
        auth = getAuth(app);
        analytics = firebaseConfig.appId ? getAnalytics(app) : null;
    } catch (err) {
        console.warn('[Warning] Firebase initialization failed:', err?.message || err);
        app = null;
        auth = createStubAuth();
        analytics = null;
    }
} else {
    console.warn('[Warning] Firebase config not set — running without Firebase Auth.');
}

export { app, auth, analytics, isFirebaseConfigured };
export default app;
