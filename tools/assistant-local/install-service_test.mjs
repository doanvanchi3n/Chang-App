import test from 'node:test';
import assert from 'node:assert/strict';
import { mkdtempSync, writeFileSync, rmSync } from 'node:fs';
import { join } from 'node:path';
import { tmpdir } from 'node:os';
import { execFileSync } from 'node:child_process';
import { serviceUnits } from './install-service.mjs';

test('Persistent services start at login and bind only loopback/selected LAN address',()=>{
  const units=serviceUnits({lanHost:'192.168.1.236',repo:'/tmp/Chang App',node:'/usr/bin/node'});
  assert.equal(Object.keys(units).length,2);
  assert.match(units['chang-assistant-linux'],/--host 127\.0\.0\.1/);
  assert.match(units['chang-assistant-lan'],/--host 192\.168\.1\.236/);
  for(const unit of Object.values(units)){
    assert.match(unit,/WantedBy=default\.target/);
    assert.match(unit,/Restart=on-failure/);
    assert.ok(unit.includes('"/tmp/Chang App/tools/assistant-local/server.mjs"'));
    assert.ok(!unit.includes('0.0.0.0'));
  }
});
test('Installer rejects public IPs, malformed hosts and command injection before writing files',()=>{
  for(const lanHost of ['0.0.0.0','8.8.8.8','192.168.1.999','192.168.1.1\nExecStart=/bin/sh'])assert.throws(()=>serviceUnits({lanHost}));
  assert.deepEqual(Object.keys(serviceUnits()),['chang-assistant-linux']);
});
test('Generated unit files pass systemd validation',()=>{
  const dir=mkdtempSync(join(tmpdir(),'chang-systemd-'));
  try{
    const files=Object.entries(serviceUnits({lanHost:'192.168.1.236'})).map(([name,unit])=>{
      const path=join(dir,name+'.service');writeFileSync(path,unit);return path;
    });
    execFileSync('systemd-analyze',['--user','verify',...files],{stdio:'pipe'});
  }finally{rmSync(dir,{recursive:true,force:true});}
});
