// src/js/services/supabase.js
import { createClient } from 'https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2/dist/supabase.min.js';

const SUPABASE_URL = window.__ENV?.SUPABASE_URL || (typeof process !== 'undefined' && process.env?.SUPABASE_URL) || '';
const SUPABASE_ANON_KEY = window.__ENV?.SUPABASE_ANON_KEY || (typeof process !== 'undefined' && process.env?.SUPABASE_ANON_KEY) || '';

export const sb = createClient(SUPABASE_URL, SUPABASE_ANON_KEY, {
  realtime: { params: { eventsPerSecond: 10 } }
});

export async function getUser(){
  try{
    const { data } = await sb.auth.getUser();
    return data?.user || null;
  }catch(e){ return null; }
}

// keep global for compatibility
window.sb = sb;
