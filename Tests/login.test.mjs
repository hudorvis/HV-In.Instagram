import test from "node:test"
import assert from "node:assert/strict"
import {randomUUID,createHash} from "node:crypto"
import worker from "../Login/worker.mjs"

test("login, callback binding, rejection and exchange", async t => {
  const env = {IG_APP_ID:"123", IG_APP_SECRET:randomUUID(), STATE_SECRET:randomUUID(), PUBLIC_ORIGIN:"https://example.org"}
  const req = (path, init) => worker.fetch(new Request(env.PUBLIC_ORIGIN + path, init),env)
  const verifier = randomUUID() + randomUUID()
  const challenge = createHash("sha256").update(verifier).digest("hex")
  assert.equal((await req("/start?challenge=123")).status,400)
  const start = await req("/start?challenge=" + challenge)
  const url = new URL(start.headers.get("location"))
  assert.equal(url.host, "www.instagram.com")
  assert.equal(url.searchParams.get("scope"), "instagram_business_basic")
  assert.equal(url.searchParams.get("redirect_uri"),env.PUBLIC_ORIGIN+"/callback")
  const state = url.searchParams.get("state")
  const headers = {cookie:start.headers.get("set-cookie").split(";")[0]}
  const callback = "/callback?code=test&state="+state
  assert.equal((await req(callback)).status,400)
  assert.equal((await req(callback+"1",{headers})).status,400)
  const result = await req(callback,{headers})
  const redirect = new URL(result.headers.get("location"))
  assert.equal(redirect.protocol,"au.h-v.in.instagram:")
  assert.equal(redirect.host,"login")
  const proof = redirect.searchParams.get("proof")
  const exchange = extra => req("/exchange",{method:"POST",headers:{"Content-Type":"application/json"},
    body:JSON.stringify({code:"test",state,verifier,proof,...extra})})
  const mock = t.mock.method(globalThis,"fetch", async (path, opts) => {
    assert.equal(path, "https://api.instagram.com/oauth/access_token")
    assert.equal(opts.body.get("client_secret"),env.IG_APP_SECRET)
    return Response.json({access_token:"example", user_id:"42"})
  })
  assert.equal((await exchange({verifier:randomUUID()+randomUUID()})).status,400)
  assert.equal((await exchange({code:"other"})).status,400)
  assert.equal((await exchange({proof:""})).status,400)
  assert.equal(mock.mock.callCount(),0)
  const response = await exchange({})
  assert.equal(response.headers.get("cache-control"),"no-store")
  assert.deepEqual(await response.json(),{access_token:"example"})
  assert.equal(mock.mock.callCount(),1)
  t.mock.method(Date,"now",()=>Number(state.split(".")[1])+601000)
  assert.equal((await exchange({})).status,400)
})
