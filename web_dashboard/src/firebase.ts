import { initializeApp } from "firebase/app";
import { getFirestore } from "firebase/firestore";
import { getAuth } from "firebase/auth";
import { getStorage } from "firebase/storage";

const firebaseConfig = {
  apiKey: "AIzaSyAmmCgKHoiAAbPFoCCcdJ16cqiCGycFr2M",
  appId: "1:479596177740:web:227d4ff82320ae6b7487e9",
  messagingSenderId: "479596177740",
  projectId: "biomechai-fitness",
  authDomain: "biomechai-fitness.firebaseapp.com",
  storageBucket: "biomechai-fitness.firebasestorage.app",
};

const app = initializeApp(firebaseConfig);
export const db      = getFirestore(app);
export const auth    = getAuth(app);
export const storage = getStorage(app);
