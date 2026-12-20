// Cloudflare Worker. No third-party packages. Configure through Worker settings.
// Never enable request URL, body, cookie or response logging on these routes.
const bytes = s => new TextEncoder().encode(s)
const hex = buf => Array.from(new Uint8Array(buf), n => n.toString(16).padStart(2, "0")).join("")
const hash = async s => hex(await crypto.subtle.digest("SHA-256", bytes(s)))
const headers = { "Cache-Control": "no-store", "Referrer-Policy": "no-referrer",
  "X-Content-Type-Options": "nosniff", "Content-Security-Policy": "default-src 'none'; frame-ancestors 'none'" }
const fail = (status = 400) => new Response("Login unavailable. Return to the app and try again.", { status, headers })
const redirect = (location, cookie) => new Response(null, { status: 302,
  headers: { ...headers, Location: location.toString(), "Set-Cookie": cookie } })
const cookie = (value, seconds) =>
  "__Host-hvlogin=" + value + "; Path=/; HttpOnly; Secure; SameSite=Lax; Max-Age=" + seconds

async function mac(env, text) {
  const key = await crypto.subtle.importKey("raw", bytes(env.STATE_SECRET), {name:"HMAC", hash:"SHA-256"}, false, ["sign"])
  return hex(await crypto.subtle.sign("HMAC", key, bytes(text)))
}
async function valid(env, state) {
  if (!/^[0-9a-f]{64}\.\d{13}\.[0-9a-f]{64}$/.test(state)) return false
  const [challenge, issued, signature] = state.split(".")
  const age = Date.now() - Number(issued)
  if (age < 0 || age > 600000) return false
  return await mac(env, challenge + "." + issued) === signature
}

export default {
  async fetch(req, env) {
    try {
      const url = new URL(req.url)
      if (!env.IG_APP_ID || !env.IG_APP_SECRET || !env.STATE_SECRET || env.STATE_SECRET.length < 32 ||
          url.origin !== env.PUBLIC_ORIGIN || url.protocol !== "https:") return fail(503)
      const callback = env.PUBLIC_ORIGIN + "/callback"
      if (req.method === "GET" && url.pathname === "/start") {
        const challenge = url.searchParams.get("challenge")
        if (!/^[0-9a-f]{64}$/.test(challenge)) return fail()
        const body = challenge + "." + Date.now()
        const state = body + "." + await mac(env, body)
        const next = new URL("https://www.instagram.com/oauth/authorize")
        next.search = new URLSearchParams({client_id: env.IG_APP_ID, redirect_uri: callback,
          response_type:"code", scope:"instagram_business_basic", state, enable_fb_login:"0", force_authentication:"1"})
        return redirect(next, cookie(state,600))
      }
      if (req.method === "GET" && url.pathname === "/callback") {
        const state = url.searchParams.get("state") || ""
        const cookies = (req.headers.get("cookie") || "").split(/;\s*/)
        if (!await valid(env,state) || !cookies.includes("__Host-hvlogin=" + state)) return fail()
        const code = url.searchParams.get("code")
        const next = new URL("au.h-v.in.instagram://login")
        if (code && code.length <= 4096) {
          next.search = new URLSearchParams({code, state, proof:await mac(env, "callback:" + state + ":" + code)})
        } else {
          next.search = "error=cancelled"
        }
        return redirect(next, cookie("",0))
      }
      if (req.method === "POST" && url.pathname === "/exchange") {
        if (req.headers.get("content-type") !== "application/json" || Number(req.headers.get("content-length")) > 8192) return fail()
        const {code, state, verifier, proof} = await req.json()
        if (typeof code !== "string" || !code || code.length > 4096 ||
            typeof verifier !== "string" || !/^[a-fA-F0-9-]{72}$/.test(verifier) ||
            typeof state !== "string" || !await valid(env,state) || await hash(verifier) !== state.split(".")[0] ||
            proof !== await mac(env, "callback:" + state + ":" + code)) return fail()
        const form = new FormData()
        for (const [k,v] of Object.entries({client_id:env.IG_APP_ID,client_secret:env.IG_APP_SECRET,
          grant_type:"authorization_code", redirect_uri:callback,code})) form.set(k,v)
        const reply = await fetch("https://api.instagram.com/oauth/access_token",
          {method:"POST", body:form, redirect:"error"})
        if (!reply.ok) return fail(401)
        const data = await reply.json()
        const token = data.access_token ?? data.data?.[0]?.access_token
        if (typeof token !== "string" || !token) return fail(401)
        return Response.json({access_token:token}, {headers})
      }
      return fail(404)
    } catch { return fail() }
  }
}
