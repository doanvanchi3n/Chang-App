import { mkdirSync, writeFileSync } from 'node:fs';
import { homedir } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { execFileSync } from 'node:child_process';
import { isDemoHost } from './server.mjs';

const repository = resolve(dirname(fileURLToPath(import.meta.url)), '../..');
const quote = value => '"'+value.replace(/\\/g,'\\\\').replace(/"/g,'\\"').replace(/%/g,'%%')+'"';

// Real unit files survive a reboot; transient systemd-run units do not.
export function serviceUnits({lanHost, repo=repository, node=process.execPath}={}) {
  if(lanHost!==undefined&&!isDemoHost(lanHost))throw Error('LAN host must be a private IPv4 address.');
  const hosts={'chang-assistant-linux':'127.0.0.1',...(lanHost?{'chang-assistant-lan':lanHost}:{})};
  return Object.fromEntries(Object.entries(hosts).map(([name,host])=>[name,`[Unit]
Description=Chang local AI (${host})
StartLimitIntervalSec=0

[Service]
Type=exec
ExecStart=${quote(node)} ${quote(join(repo,'tools/assistant-local/server.mjs'))} --host ${host}
Restart=on-failure
RestartSec=5

[Install]
WantedBy=default.target
`]));
}

if(process.argv[1]&&import.meta.url===pathToFileURL(process.argv[1]).href){
  const units=serviceUnits({lanHost:process.argv[2]});
  const folder=join(process.env.XDG_CONFIG_HOME||join(homedir(),'.config'),'systemd/user');
  mkdirSync(folder,{recursive:true});
  for(const [name,content] of Object.entries(units))writeFileSync(join(folder,name+'.service'),content,{mode:0o644});
  const run=args=>execFileSync('systemctl',['--user',...args],{stdio:'inherit'});
  run(['daemon-reload']);
  run(['enable','--now',...Object.keys(units)]);
  run(['restart',...Object.keys(units)]);
  console.log('Backend installed for future logins. Ollama must also be running.');
}
