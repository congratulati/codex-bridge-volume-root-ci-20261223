import test from 'node:test';
import assert from 'node:assert/strict';
import {mkdtemp,mkdir,rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import path from 'node:path';
import {ProjectGrants} from './project-grants.mjs';
async function fixture() {
 const dir = await mkdtemp(path.join(tmpdir(),'bridge-grants-test-'));
 const a=path.join(dir,'a'), b=path.join(dir,'b'), c=path.join(dir,'c');
 await Promise.all([mkdir(a),mkdir(b),mkdir(c)]);
 return {dir,a,b,c,cleanup:()=>rm(dir,{recursive:true,force:true})};
}
test('full replacement keeps independent valid roots and revokes excluded root',async()=> {
 const f=await fixture();try {
 const grants=new ProjectGrants();
 await grants.sync('paired',[f.a,f.b,f.c]);
 await grants.sync('paired',[f.a,f.c]);
 await grants.require('paired',f.a);await grants.require('paired',f.c);
 await assert.rejects(grants.require('paired',f.b),{code:'project_not_authorized'});
 } finally {await f.cleanup();}
});
test('failed sync clears stale grants, subsequent valid sync restores only its roots',async()=> {
 const f=await fixture();try {
 const grants=new ProjectGrants();await grants.sync('paired',[f.a,f.b]);
 await assert.rejects(grants.sync('paired',[f.a,path.join(f.dir,'missing')]));
 await assert.rejects(grants.require('paired',f.a),{code:'project_not_authorized'});
 await grants.sync('paired',[f.c]);await grants.require('paired',f.c);
 await assert.rejects(grants.require('paired',f.b),{code:'project_not_authorized'});
 } finally {await f.cleanup();}
});
test('revoking in-flight sync cannot resurrect grants',async()=> {
 const f=await fixture();try {
 const grants=new ProjectGrants();const pending=grants.sync('paired',[f.a]);
 grants.revoke('paired');await assert.rejects(pending,{code:'project_sync_superseded'});
 await assert.rejects(grants.require('paired',f.a),{code:'project_not_authorized'});
 } finally {await f.cleanup();}
});
test('superseded snapshot cannot overwrite last sync',async()=> {
 const f=await fixture();try {
 const grants=new ProjectGrants();const old=grants.sync('paired',[f.a]);
 const next=grants.sync('paired',[f.b]);
 await assert.rejects(old,{code:'project_sync_superseded'});await next;
 await grants.require('paired',f.b);
 await assert.rejects(grants.require('paired',f.a),{code:'project_not_authorized'});
 } finally {await f.cleanup();}
});
test('separate pairing remains independent',async()=> {
 const f=await fixture();try {
 const grants=new ProjectGrants();
 await grants.sync('first',[f.a]);await grants.sync('second',[f.b]);
 await assert.rejects(grants.sync('first',[path.join(f.dir,'bad')]));
 await grants.require('second',f.b);
 await assert.rejects(grants.require('first',f.a),{code:'project_not_authorized'});
 } finally {await f.cleanup();}
});
