import test from 'node:test';
import assert from 'node:assert/strict';
import { createLocalServer,localConfig } from './server.mjs';

test('local config reuses only public Supabase values and no service key',()=>{
  const config=localConfig({});assert.ok(config.SUPABASE_URL.startsWith('https://'));assert.ok(config.SUPABASE_ANON_KEY);assert.equal(config.SUPABASE_SERVICE_ROLE_KEY,undefined);
});
test('LAN server health, auth and browser-origin guard do not call model generation',async()=>{
  const calls=[];const server=createLocalServer({fetcher:async url=>{calls.push(url);return new Response(JSON.stringify({models:[{name:'qwen3:1.7b'}]}));}});
  await new Promise(resolve=>server.listen(0,'127.0.0.1',resolve));
  try{
    const url=`http://127.0.0.1:${server.address().port}`;
    assert.equal((await fetch(url+'/health')).status,200);
    assert.equal((await fetch(url+'/assistant/replies',{method:'POST',body:'{}'})).status,401);
    assert.equal((await fetch(url+'/assistant/replies',{method:'POST',headers:{Origin:'https://other.test'},body:'{}'})).status,403);
    assert.ok(calls.every(u=>u.endsWith('/api/tags')));
  }finally{server.closeAllConnections();await new Promise(resolve=>server.close(resolve));}
});
