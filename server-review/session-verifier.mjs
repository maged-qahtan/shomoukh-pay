// Server-only verifier using configured Supabase Auth origin, never a caller-supplied URL.
export function createSessionVerifier({origin,publishableKey,fetcher=fetch}){
 const base=new URL(origin);if(base.protocol!=='https:'||base.username||base.password||base.pathname!=='/'||base.search||base.hash)throw Error('invalid auth origin');
 return async token=>{if(typeof token!=='string'||token.length>8192)return null;
 const res=await fetcher(new URL('/auth/v1/user',base),{headers:{apikey:publishableKey,Authorization:'Bearer '+token},redirect:'error',cache:'no-store',signal:AbortSignal.timeout(5000)});
 if(!res.ok)return null;const u=await res.json();if(typeof u.id!=='string'||u.is_anonymous!==false)return null;return {id:u.id,isAnonymous:false};
 };
}
