// src/js/components/auth.js
import { sb } from '../services/supabase.js';

export async function signUp(email, password) {
  return await sb.auth.signUp({ email, password });
}

export async function signIn(email, password) {
  return await sb.auth.signInWithPassword({ email, password });
}

export async function signOut() {
  return await sb.auth.signOut();
}

export async function getSession() {
  const { data } = await sb.auth.getSession();
  return data?.session || null;
}

export function onAuthStateChange(callback) {
  return sb.auth.onAuthStateChange((event, session) => callback(event, session));
}
