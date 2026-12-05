import http from 'node:http';
import { readFileSync } from 'node:fs';
import { pathToFileURL } from 'node:url';
import { createAssistantHandler } from '../../supabase/functions/study-assistant/handler.mjs';

export function isDemoHost(host) {
  return typeof host==='string' && /^(127\.|10\.|192\.168\.|172\.(1[6-9]|2\d|3[01])\.)\d{1,3}(\.\d{1,3}){0,2}$/.test(host)
    && host.split('.').length===4 && host.split('.').every(n=>Number(n)<=255);
}

export function localConfig(env=process.env) {
  // Reuse the Flutter project's public Supabase defaults; never require a service key.
  const dart=readFileSync(new URL('../../lib/core/config/supabase_config.dart',import.meta.url),'utf8');
  const fallback=name=>dart.match(new RegExp(`'${name}',\\s*defaultValue:\\s*'([^']+)'`))?.[1];
  return {AI_PROVIDER:'ollama',SUPABASE_URL:env.SUPABASE_URL??fallback('SUPABASE_URL'),SUPABASE_ANON_KEY:env.SUPABASE_PUBLISHABLE_KEY??env.SUPABASE_ANON_KEY??fallback('SUPABASE_PUBLISHABLE_KEY')};
}
export function createLocalServer({env=localConfig(),fetcher=fetch}={}) {
  const handler=createAssistantHandler({env,fetcher});
  let active=0;
  return http.createServer(async(req,res)=>{
    const reply=(status,body)=>{res.writeHead(status,{'Content-Type':'application/json; charset=utf-8','Cache-Control':'no-store'});res.end(JSON.stringify(body));};
    try {
      if(req.headers.origin)return reply(403,{error:{code:'ORIGIN',message:'API demo chỉ dùng cho ứng dụng Android trong LAN.'}});
      if(req.method==='GET'&&req.url==='/health') {
        try {const r=await fetcher('http://127.0.0.1:11434/api/tags',{signal:AbortSignal.timeout(3000)});const data=await r.json();
          const ready=r.ok&&data.models?.some(m=>m.name==='qwen3:1.7b');return reply(ready?200:503,{status:ready?'ready':'model_missing',model:'qwen3:1.7b'});
        }catch{return reply(503,{status:'ollama_unavailable'});}
      }
      if(req.method!=='POST'||req.url!=='/assistant/replies')return reply(404,{error:{code:'NOT_FOUND',message:'Không tìm thấy API.'}});
      if(active)return reply(409,{error:{code:'PENDING',message:'Laptop đang xử lý một lượt. Tin nhắn được giữ, hãy thử lại sau.'}});
      let body='';for await(const chunk of req){body+=chunk;if(Buffer.byteLength(body)>4096)return reply(413,{error:{code:'VALIDATION',message:'Yêu cầu quá dài.'}});}
      active++;
      try {
        const response=await handler(new Request('http://local/assistant/replies',{method:'POST',headers:{authorization:req.headers.authorization??'',apikey:env.SUPABASE_ANON_KEY??'','content-type':'application/json'},body}));
        res.writeHead(response.status,{'Content-Type':'application/json; charset=utf-8','Cache-Control':'no-store'});res.end(await response.text());
      }finally{active--;}
    }catch{if(!res.headersSent)reply(500,{error:{code:'SERVER_ERROR',message:'Chưa xử lý được yêu cầu. Hãy thử lại.'}});else res.end();}
  });
}

if(process.argv[1]&&import.meta.url===pathToFileURL(process.argv[1]).href){
  const host=process.argv[process.argv.indexOf('--host')+1] ?? '127.0.0.1';
  if(!process.argv.includes('--host')){console.error('Chạy với --host IP_WIFI_LAPTOP (hoặc 127.0.0.1 để kiểm tra trên máy).');process.exit(1);}
  if(!isDemoHost(host)){
    console.error('Chỉ bind một địa chỉ IPv4 nội bộ hoặc loopback; không dùng 0.0.0.0.');process.exit(1);
  }
  const server=createLocalServer();server.requestTimeout=100000;server.headersTimeout=10000;
  server.on('error',e=>{console.error(`Không mở được backend: ${e.code}`);process.exitCode=1;});
  server.listen(8080,host,()=>console.log(`Chặng AI local: http://${host}:8080 · Ollama 127.0.0.1:11434 · qwen3:1.7b`));
  process.on('SIGINT',()=>server.close());process.on('SIGTERM',()=>server.close());
}
