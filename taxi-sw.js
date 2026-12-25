/* أور ستور: يحفظ التطبيق على الموبايل حتى يفتح مباشرة، ويعرض إشعارات الرحلة */
const C='ur-1',whole=async r=>{const t=await r.clone().text();return/<\/html>\s*$/.test(t)&&/name="ur-v"/.test(t)};
const keep=async(u,r)=>{try{if(r&&r.ok&&r.status==200&&await whole(r))await(await caches.open(C)).put(u,r.clone())}catch(e){}};
const base=u=>u.split('#')[0].split('?')[0];
self.addEventListener('install',e=>{self.skipWaiting();e.waitUntil((async()=>{try{const u=base(self.registration.scope);if(/\.html$/.test(u)&&!await(await caches.open(C)).match(u))await keep(u,await fetch(u))}catch(e){}})())});
self.addEventListener('activate',e=>e.waitUntil((async()=>{for(const k of await caches.keys())if(k.startsWith('ur-')&&k!=C)await caches.delete(k);await self.clients.claim()})()));
self.addEventListener('fetch',e=>{const q=e.request;if(q.method!='GET'||new URL(q.url).origin!=location.origin)return;const u=base(q.url);if(!/\/taxi\.html$/.test(u))return;
 if(q.mode=='navigate'){e.respondWith((async()=>{const c=await(await caches.open(C)).match(u);const n=fetch(u,{cache:'no-cache'}).then(async r=>{await keep(u,r);return r});if(c){e.waitUntil(n.catch(()=>0));return c}return n})());return}
 if(!/[?]/.test(q.url))e.respondWith(fetch(q).then(async r=>{await keep(u,r);return r}))});
self.addEventListener('notificationclick',e=>{e.notification.close();const u=(e.notification.data&&e.notification.data.u)||'./taxi.html';e.waitUntil(self.clients.matchAll({type:'window',includeUncontrolled:true}).then(L=>{const w=L.find(c=>c.url.split('#')[0]===u)||L.find(c=>c.url.includes('taxi'));return w?w.focus():self.clients.openWindow(u)}))});
