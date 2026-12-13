const assert = require('node:assert/strict');
const {createHash, randomBytes, randomUUID} = require('node:crypto');
const {readFile} = require('node:fs/promises');
const {join: joinPath} = require('node:path');
const {test} = require('node:test');
const {runInNewContext} = require('node:vm');
const appSdk = require('firebase/app');
const authSdk = require('firebase/auth');
const storeSdk = require('firebase/firestore');

const projectId = 'demo-chaenggyeotshot-share';
const localhost = '127.0.0.1';

function ensureEmulators() {
  assert.equal(process.env.GCLOUD_PROJECT, projectId,
    'Start the isolated demo project with run_emulators.ps1 -Test.');
  for (const [variable, port] of [
    ['FIREBASE_AUTH_EMULATOR_HOST', 9099],
    ['FIRESTORE_EMULATOR_HOST', 8087],
  ]) {
    assert.equal(process.env[variable], `${localhost}:${port}`,
      `${variable} has to point to the isolated local emulator.`);
  }
}

async function client(t, label, signedIn = true) {
  const app = appSdk.initializeApp({
    projectId,
    apiKey: 'demo-only-api-key',
    appId: '1:1234567890:web:2d4abce17fd01080aabbcc',
    authDomain: `${projectId}.firebaseapp.com`,
  }, `${label}-${randomUUID()}`);
  t.after(() => appSdk.deleteApp(app));

  const auth = authSdk.getAuth(app);
  authSdk.connectAuthEmulator(auth, `http://${localhost}:9099`, {
    disableWarnings: true,
  });
  const firestore = storeSdk.initializeFirestore(app, {
    localCache: storeSdk.memoryLocalCache(),
  });
  storeSdk.connectFirestoreEmulator(firestore, localhost, 8087);
  if (signedIn) {
    await authSdk.createUserWithEmailAndPassword(
      auth, `${label}-${randomUUID()}@example.test`, 'emulator-fixture-only',
    );
  }
  return {
    auth,
    firestore,
    uid: auth.currentUser?.uid,
    doc: (path) => storeSdk.doc(firestore, path),
    collection: (path) => storeSdk.collection(firestore, path),
  };
}

function denied(error) {
  return typeof error.code === 'string' &&
    error.code.endsWith('permission-denied');
}


async function serverDocument(ref) {
  return (await storeSdk.getDocFromServer(ref)).data();
}

function waitForUpdate(ref, matches) {
  return new Promise((resolve, reject) => {
    const timer = setTimeout(() => {
      stop();
      reject(new Error('No matching server snapshot was received.'));
    }, 12_000);
    const stop = storeSdk.onSnapshot(ref, {includeMetadataChanges: true},
      (snapshot) => {
        if (!snapshot.metadata.fromCache && matches(snapshot.data())) {
          clearTimeout(timer);
          stop();
          resolve(snapshot.data());
        }
      }, (error) => {
        clearTimeout(timer);
        stop();
        reject(error);
      });
  });
}

const seed = {
  name: '합성 여행용 물병',
  quantity: 1,
  category: 'other',
  returnTarget: true,
  returnOnly: false,
  departureChecked: false,
  returnChecked: false,
};

test('Hosting serves a generic invite page and copies links only on request', async () => {
  const hostingOnly = process.env.GCLOUD_PROJECT === 'demo-chaenggyeotshot-invite-static';
  assert.ok(hostingOnly || process.env.GCLOUD_PROJECT === projectId);
  const hostingPort = hostingOnly ? 5002 : 5000;
  const token = 't'.repeat(43);
  const utf8Page = await fetch(`http://${localhost}:${hostingPort}/invite/#${token}`);
  assert.equal(utf8Page.status, 200);
  assert.equal(utf8Page.headers.get('referrer-policy'), 'no-referrer');
  assert.match(utf8Page.headers.get('content-security-policy'), /default-src 'none'/);
  const page = await utf8Page.text();
  assert.match(page, /앱을 설치하고/);
  assert.match(page, /내 여행.*함께 챙기는 여행.*초대 링크 입력/);
  assert.equal(page.includes(token), false);
  assert.equal(page.includes('https:'), false);

  const script = await readFile(joinPath(__dirname, '../public/invite/copy-link.js'), 'utf8');
  const elements = {
    'copy-invitation': {hidden: true},
    'copy-feedback': {},
    'copy-manually': {
      hidden: true, value: '', focus() {}, select() {},
    },
  };
  const handlers = {};
  elements['copy-invitation'].addEventListener = (event, handler) => {
    handlers[event] = handler;
  };
  const clip = [];
  const valid = `https://invite.example.invalid/invite/#${token}`;
  const window = {
    location: {href: valid},
    addEventListener(event, handler) { handlers[event] = handler; },
  };
  const navigator = {
    clipboard: {writeText: async (text) => clip.push(text)},
  };
  runInNewContext(script, {
    URL, window, navigator,
    document: {getElementById: (id) => elements[id]},
  });
  assert.equal(elements['copy-invitation'].hidden, false);
  assert.deepEqual(clip, []);
  await handlers.click();
  assert.deepEqual(clip, [valid]);
  navigator.clipboard.writeText = async () => { throw new Error('Unavailable'); };
  await handlers.click();
  assert.equal(elements['copy-manually'].value, valid);
  handlers.pagehide();
  assert.equal(elements['copy-manually'].value, '');
  window.location.href = `https://invite.example.invalid/invite/?extra=1#${token}`;
  await handlers.click();
  assert.equal(elements['copy-manually'].value, '');
});

test('Hosting serves the phone APK certificate for Android App Links without redirection', async () => {
  const hostingOnly = process.env.GCLOUD_PROJECT === 'demo-chaenggyeotshot-invite-static';
  assert.ok(hostingOnly || process.env.GCLOUD_PROJECT === projectId);
  const port = hostingOnly ? 5002 : 5000;
  const response = await fetch(`http://${localhost}:${port}/.well-known/assetlinks.json`,
    {redirect: 'error'});
  assert.equal(response.status, 200);
  assert.match(response.headers.get('content-type'), /^application\/json\b/);
  const links = await response.json();
  assert.equal(links.length, 1);
  assert.deepEqual(links[0].relation, ['delegate_permission/common.handle_all_urls']);
  assert.equal(links[0].target.namespace, 'android_app');
  assert.equal(links[0].target.package_name, 'com.example.chaenggyeotshot');
  // Same personal update signer validated by tool/build_phone.ps1.
  assert.deepEqual(links[0].target.sha256_cert_fingerprints, [
    '2D:AD:63:83:D0:D1:F2:A6:5F:83:F7:02:CE:02:DF:37:50:F6:7F:CB:C2:43:27:39:A2:18:7A:C1:25:9E:52:E6',
  ]);
});

const {serverTimestamp, getDocsFromServer, updateDoc, setDoc, writeBatch, arrayUnion, arrayRemove, increment} = storeSdk;
const id = () => randomUUID().replaceAll('-', '').slice(0,20);
const digest = (token) => createHash('sha256').update(token).digest('hex');
const stamp = () => serverTimestamp();
const row = (position) => ({...seed, position, departureRevision:0, returnRevision:0});
const list = (l) => 'sharedLists/'+l;
const member = (l,u) => list(l)+'/members/'+u;
const index = (l,u) => 'sharedUsers/'+u+'/lists/'+l;
const registry = (l) => list(l)+'/ownerPrivate/invites';
const secret = (k) => 'sharedInvites/'+k;
const first = (L) => list(L.id)+'/items/'+L.items[0];
function enrol(b, c, L, role, generation) {
  const data={role,active:true,generation};
  b.set(c.doc(member(L.id,c.uid)),data);
  b.set(c.doc(index(L.id,c.uid)),{...data,name:L.name});
}
async function publish(c,count=1, extra={}) {
  const L={id:id(),name:'공유 여행',generation:randomBytes(24).toString('base64url'),items:Array.from({length:count},id)};
  const b=writeBatch(c.firestore);
  const limit=c.doc('sharedUsers/'+c.uid+'/limits/publish');
  const old=await serverDocument(limit);
  b.set(limit,{listId:L.id,count:old?old.count+1:1,start:old?.start??stamp()});
  b.set(c.doc(list(L.id)),{active:true,ownerUid:c.uid,name:L.name,createdAt:stamp(),
    memberCount:1,memberIds:[c.uid],itemIds:L.items,itemCount:count,nextPosition:count});
  enrol(b,c,L,'owner',L.generation);
  L.items.forEach((v,i)=>b.set(c.doc(list(L.id)+'/items/'+v),{...row(i),...extra}));
  await b.commit();
  return L;
}
async function issue(c,L,createdAt=stamp()) {
  const key=digest(randomBytes(32).toString('base64url'));
  const b=writeBatch(c.firestore);
  b.set(c.doc(registry(L.id)),{digests:[key]});
  b.set(c.doc(secret(key)),{inviteId:randomBytes(16).toString('base64url'),listId:L.id,name:L.name,status:'open',createdAt});
  await b.commit();
  return key;
}
function join(c,L,key,role='member') {
  const b=writeBatch(c.firestore);
  b.update(c.doc(secret(key)),{status:'used',usedBy:c.uid,usedGeneration:key});
  b.update(c.doc(list(L.id)),{memberCount:increment(1),memberIds:arrayUnion(c.uid),lastMember:c.uid});
  enrol(b,c,L,role,key);
  return b.commit();
}
function kick(c,L,u) {
  const b=writeBatch(c.firestore);
  b.update(c.doc(list(L.id)),{memberCount:increment(-1),memberIds:arrayRemove(u),lastMember:u});
  b.delete(c.doc(member(L.id,u)));
  b.delete(c.doc(index(L.id,u)));
  return b.commit();
}
function close(c,L,members,keys=[]) {
  const b=writeBatch(c.firestore);
  b.set(c.doc(list(L.id)),{active:false,closedAt:stamp()});
  for(const u of members) {
    b.delete(c.doc(member(L.id,u)));
    b.delete(c.doc(index(L.id,u)));
  }
  for(const i of L.items)b.delete(c.doc(list(L.id)+'/items/'+i));
  if(keys.length)b.delete(c.doc(registry(L.id)));
  for(const k of keys)b.set(c.doc(secret(k)),{status:'retired'});
  return b.commit();
}
const deny = (promise)=>assert.rejects(promise,denied);
const read = (c,path)=>serverDocument(c.doc(path));

test('Spark publication limits, restricted fields, private membership and 100-item close',async(t)=>{
  ensureEmulators();
  const c=await client(t,'owner');
  const other=await client(t,'other');
  const anon=await client(t,'anon',false);
  const L=await publish(c,100);
  assert.equal((await getDocsFromServer(c.collection(list(L.id)+'/items'))).size,100);
  await deny(read(anon,list(L.id)));
  await deny(read(other,first(L)));
  await deny(read(other,index(L.id,c.uid)));
  await deny(getDocsFromServer(other.collection('sharedLists')));
  await deny(publish(c,101));
  await deny(publish(c,1,{memo:'not shared'}));
  await deny(publish(c,1,{quantity:0}));
  await deny(updateDoc(c.doc(list(L.id)),{ownerUid:other.uid}));
  await deny(setDoc(other.doc(index(L.id,other.uid)),{active:true}));
  await deny(setDoc(other.doc(member(L.id,other.uid)),{role:'member',active:true,generation:'x'.repeat(64)}));
  await close(c,L,[c.uid]);
  await deny(read(c,first(L)));
  assert.equal(await read(c,index(L.id,c.uid)),undefined);
});

test('Spark invitation requires exact lookup, server time, atomic single use and fresh generation',async(t)=>{
  ensureEmulators();
  const [c,a,b,n]=await Promise.all([client(t,'owner'),client(t,'guestA'),client(t,'guestB'),client(t,'anon',false)]);
  const L=await publish(c);
  await deny(issue(c,L,storeSdk.Timestamp.fromMillis(Date.now()+60000)));
  const revoked=await issue(c,L);
  await updateDoc(c.doc(secret(revoked)),{status:'revoked'});
  await deny(read(a,secret(revoked)));
  await deny(join(a,L,revoked));
  const expired=await issue(c,L);
  // Privileged fixture creation is limited to the loopback demo endpoint.
  const response=await fetch('http://127.0.0.1:8087/v1/projects/'+projectId+'/databases/(default)/documents/'+secret(expired)+'?updateMask.fieldPaths=createdAt',{
    method:'PATCH', headers:{Authorization:'Bearer owner','Content-Type':'application/json'},
    body:JSON.stringify({fields:{createdAt:{timestampValue:new Date(Date.now()-48*3600000-1000).toISOString()}}})});
  assert.ok(response.ok);
  await deny(read(a,secret(expired)));
  await deny(join(a,L,expired));
  const key=await issue(c,L);
  assert.equal((await read(a,secret(key))).name,L.name);
  await deny(read(n,secret(key)));
  await deny(getDocsFromServer(a.collection('sharedInvites')));
  await deny(read(a,registry(L.id)));
  await deny(read(a,list(L.id)));
  await deny(join(a,L,key,'owner'));
  await deny(updateDoc(a.doc(secret(key)),{status:'used',usedBy:a.uid,usedGeneration:key}));
  const results=await Promise.allSettled([join(a,L,key),join(b,L,key)]);
  if(results.every(r=>r.status==='rejected'))throw results[0].reason;
  assert.equal(results.filter(r=>r.status==='fulfilled').length,1);
  const [g,x]=results[0].status==='fulfilled'?[a,b]:[b,a];
  await deny(read(x,secret(key)));
  await deny(join(x,L,key));
  await deny(issue(g,L));
  await deny(kick(g,L,c.uid));
  await deny(close(g,L,[g.uid,c.uid]));
  await deny(updateDoc(g.doc(first(L)),{name:'다른 이름'}));
  const update={departureChecked:true,departureRevision:1,writer:c.uid,generation:L.generation};
  const changed=waitForUpdate(g.doc(first(L)),d=>d?.departureChecked===true);
  await updateDoc(c.doc(first(L)),update);
  assert.equal((await changed).returnChecked,false);
  await deny(updateDoc(g.doc(first(L)),{departureChecked:false,departureRevision:1,writer:g.uid,generation:key}));
  await deny(updateDoc(g.doc(first(L)),{departureChecked:false,departureRevision:2,returnChecked:true,returnRevision:1,writer:g.uid,generation:key}));
  const incoming=waitForUpdate(c.doc(first(L)),d=>d?.returnChecked===true);
  const check={returnChecked:true,returnRevision:1,writer:g.uid,generation:key};
  await updateDoc(g.doc(first(L)),check);
  assert.equal((await incoming).departureRevision,1);
  await updateDoc(c.doc(first(L)),{returnTarget:false,returnRevision:2});
  await deny(updateDoc(g.doc(first(L)),{...check,returnChecked:false,returnRevision:3}));
  await kick(c,L,g.uid);
  await deny(read(g,first(L)));
  await deny(join(g,L,key));
  const newer=await issue(c,L);
  await join(g,L,newer);
  await deny(updateDoc(g.doc(first(L)),{departureChecked:false,departureRevision:2,writer:g.uid,generation:key}));
  await kick(g,L,g.uid);
  await deny(read(g,list(L.id)));
  const open=await issue(c,L);
  await close(c,L,[c.uid],[open]);
  await deny(join(x,L,open));
});

test('Spark capacity stays at eight and closure removes every index',async(t)=>{
  ensureEmulators();
  const c=await client(t,'owner');
  const L=await publish(c,100);
  const members=[c];
  let key;
  for(let j=1;j<8;j++){
    const guest=await client(t,'guest'+j);
    key=await issue(c,L);
    await join(guest,L,key);
    members.push(guest);
  }
  assert.equal((await read(c,list(L.id))).memberCount,8);
  await deny(issue(c,L));
  await close(c,L,members.map(m=>m.uid),[key]);
  for(const m of members)assert.equal(await read(m,index(L.id,m.uid)),undefined);
});

test('Spark item totals cannot drift and the original publication budget is enforced',async(t)=>{
  ensureEmulators();
  const c=await client(t,'limit');
  const L=await publish(c);
  const k=L.items[0];
  const delta={itemCount:0,itemIds:[],lastItem:k};
  await deny(updateDoc(c.doc(list(L.id)),delta));
  await deny(storeSdk.deleteDoc(c.doc(first(L))));
  const b=writeBatch(c.firestore);
  b.update(c.doc(list(L.id)),delta);
  b.delete(c.doc(first(L)));
  await b.commit();
  const extra=id();
  const add=writeBatch(c.firestore);
  add.update(c.doc(list(L.id)),{itemCount:1,itemIds:[extra],lastItem:extra,nextPosition:2});
  add.set(c.doc(list(L.id)+'/items/'+extra),row(1));
  await add.commit();
  assert.equal((await read(c,list(L.id))).itemCount,1);
  for(let i=1;i<6;i++)await publish(c,0);
  await deny(publish(c,0));
});

test('Invitation just under 48 hours, wrong list, and replay after close',async(t)=>{
  ensureEmulators();
  const owner=await client(t,'creator');
  const guest=await client(t,'traveler');
  const L=await publish(owner);
  const unrelated=await publish(owner);
  const key=await issue(owner,L);
  const beforeExpiry=await fetch('http://127.0.0.1:8087/v1/projects/'+projectId+'/databases/(default)/documents/'+secret(key)+'?updateMask.fieldPaths=createdAt',{
    method:'PATCH',headers:{Authorization:'Bearer owner','Content-Type':'application/json'},
    body:JSON.stringify({fields:{createdAt:{timestampValue:new Date(Date.now()-48*3600000+60000).toISOString()}}})});
  assert.ok(beforeExpiry.ok);
  assert.equal((await read(guest,secret(key))).status,'open');
  await deny(join(guest,unrelated,key));
  await join(guest,L,key);
  await deny(read(guest,list(unrelated.id)));
  await close(owner,L,[owner.uid,guest.uid],[key]);
  await deny(read(guest,list(L.id)));
  await deny(read(guest,secret(key)));
  const revive=writeBatch(owner.firestore);
  revive.set(owner.doc(registry(unrelated.id)),{digests:[key]});
  revive.set(owner.doc(secret(key)),{inviteId:randomBytes(16).toString('base64url'),listId:unrelated.id,name:unrelated.name,status:'open',createdAt:stamp()});
  await deny(revive.commit());
});
