-- أور ستور: مسابقات الكباتن (كل أسبوعين + كل شهر) وجوائز الزبائن (كل شهر)، المراكز 1 و 2 و 3 بكل محافظة
-- النقاط تنحسب من الرحلات الحقيقية بالقاعدة، والسايق ما يگدر يغيّرها.

alter table ur.config add column if not exists contest jsonb not null default
 '{"h":[7,18],"b":[{"d":7,"t":""},{"d":5,"t":""},{"d":3,"t":""}],"m":[{"d":15,"t":""},{"d":10,"t":""},{"d":5,"t":""}]}';
update ur.config set contest=contest||'{"h":[7,18]}' where id=1 and not contest ? 'h';
update ur.config set contest=contest||'{"min":{"b":500,"m":1000,"c":60}}' where id=1 and not contest ? 'min';
update ur.config set contest=contest||'{"on":{"d":true,"c":true},"st":{"d":null,"c":null}}' where id=1 and not contest ? 'on';

create table if not exists ur.contest_wins(
 id bigserial primary key,
 kind text not null check(kind in('b','m')),
 p0 timestamptz not null, p1 timestamptz not null,
 city text not null,
 place int not null check(place between 1 and 3),
 driver uuid not null references ur.drivers(id) on delete cascade,
 pts int not null, days int not null default 0, prize text not null default '',
 paid boolean not null default false, at timestamptz not null default now(),
 unique(kind,p0,city,place));
create table if not exists ur.contest_done(kind text not null, p0 timestamptz not null, primary key(kind,p0));
alter table ur.contest_wins enable row level security;
alter table ur.contest_done enable row level security;
revoke all on ur.contest_wins, ur.contest_done from public, anon, authenticated;
revoke all on sequence ur.contest_wins_id_seq from public, anon, authenticated;

-- تشغيل/إيقاف المسابقة ويوم بدايتها: w = 'd' للكباتن، 'c' للزبائن
create or replace function ur.con(w text) returns boolean language sql stable set search_path='' as $$ select coalesce((contest->'on'->>w)::boolean,true) from ur.config where id=1 $$;
create or replace function ur.cst(w text) returns timestamptz language sql stable set search_path='' as $$ select coalesce((contest->'st'->>w)::timestamptz,'-infinity'::timestamptz) from ur.config where id=1 $$;

-- فترة المسابقة: b = كل أسبوعين تبدي السبت (من 26-12-2026)، m = الشهر، بتوقيت بغداد
create or replace function ur.cperiod(k text,t timestamptz) returns tstzrange language sql stable set search_path='' as $$
 select case when k='m' then
  tstzrange(date_trunc('month',t at time zone 'Asia/Baghdad') at time zone 'Asia/Baghdad',
            (date_trunc('month',t at time zone 'Asia/Baghdad')+interval '1 month') at time zone 'Asia/Baghdad')
 else (select tstzrange(s,s+interval '14 days') from(select (timestamp '2026-12-26 00:00'
   +floor(extract(epoch from (t at time zone 'Asia/Baghdad')-timestamp '2026-12-26 00:00')/1209600)*interval '14 days') at time zone 'Asia/Baghdad' s) x) end $$;

-- النقاط: رحلة مكتملة +10، تقييم 5 نجوم +5، قبول خلال 15 ثانية +2، إلغاء من السايق بعد القبول -10
-- ما تنحسب: رحلة أقل من كيلو، أو أكثر من رحلتين باليوم وية نفس الزبون، أو رحلة انقبلت برّه ساعات المسابقة (افتراضياً 7 الصبح لحد 6 العصر)
create or replace function ur.cpts(r tstzrange) returns table(driver uuid,pts int) language sql stable set search_path='' as $$
 with cf as(select least(greatest(coalesce((contest->'h'->>0)::int,0),0),23) h0,least(greatest(coalesce((contest->'h'->>1)::int,24),1),24) h1 from ur.config where id=1),
 d as(select o.driver,o.km,o.star_d,o.at,o.accepted_at,
   row_number() over(partition by o.driver,o.customer,(o.ended_at at time zone 'Asia/Baghdad')::date order by o.ended_at,o.id) rn
   from ur.orders o,cf where o.status='done' and o.driver is not null and o.ended_at is not null and o.ended_at<@r and ur.con('d') and o.ended_at>=ur.cst('d')
    and extract(hour from o.accepted_at at time zone 'Asia/Baghdad')>=cf.h0 and extract(hour from o.accepted_at at time zone 'Asia/Baghdad')<cf.h1),
 g as(select d.driver,10+case when d.star_d=5 then 5 else 0 end+case when d.accepted_at-d.at<=interval '15 seconds' then 2 else 0 end p
   from d where coalesce(d.km,0)>=1 and d.rn<=2
  union all select o.driver,-10 from ur.orders o,cf where o.status='cancelled' and o.by_driver and o.driver is not null
   and o.accepted_at is not null and coalesce(o.ended_at,o.accepted_at)<@r and ur.con('d') and coalesce(o.ended_at,o.accepted_at)>=ur.cst('d')
   and extract(hour from o.accepted_at at time zone 'Asia/Baghdad')>=cf.h0 and extract(hour from o.accepted_at at time zone 'Asia/Baghdad')<cf.h1)
 select g.driver,greatest(sum(g.p),0)::int from g group by g.driver $$;

-- يسكّر المسابقات اللي خلصت، يسجّل الفائزين، ويضيف أيام الاشتراك المجانية مرة وحدة بس
create or replace function ur.cclose() returns void language plpgsql security definer set search_path='' as $$
declare k text; r tstzrange; i int; c jsonb:=(select contest from ur.config where id=1);
begin
 foreach k in array array['b','m'] loop
  r:=ur.cperiod(k,now());
  for i in 1..3 loop
   r:=ur.cperiod(k,lower(r)-interval '1 second');
   continue when upper(r)<=timestamptz '2026-12-26 00:00+03';
   insert into ur.contest_done values(k,lower(r)) on conflict do nothing;
   continue when not found;
   insert into ur.contest_wins(kind,p0,p1,city,place,driver,pts,days,prize)
    select k,lower(r),upper(r),x.city,x.rk,x.driver,x.pts,
     least(greatest(coalesce((c->k->(x.rk::int-1)->>'d')::int,0),0),60),coalesce(c->k->(x.rk::int-1)->>'t','')
    from(select dr.city,p.driver,p.pts,row_number() over(partition by dr.city order by p.pts desc,p.driver) rk
     from ur.cpts(r) p join ur.drivers dr on dr.id=p.driver where p.pts>0 and p.pts>=coalesce((c->'min'->>k)::int,0) and dr.status='approved') x where x.rk<=3;
   update ur.drivers d set until=greatest(coalesce(d.until,now()),now())+make_interval(days=>w.days)
    from ur.contest_wins w where w.kind=k and w.p0=lower(r) and w.driver=d.id and w.days>0;
  end loop;
 end loop; end $$;

create or replace function ur.cboard(k text,r tstzrange,cty text,u uuid) returns jsonb language sql stable set search_path='' as $$
 with p as(select x.driver,x.pts,row_number() over(order by x.pts desc,x.driver) rk
   from ur.cpts(r) x join ur.drivers d on d.id=x.driver where d.city=cty and d.status='approved' and x.pts>0)
 select jsonb_build_object('start',lower(r),'end',upper(r),'n',(select count(*) from p),
  'me',coalesce((select jsonb_build_object('pts',p.pts,'rk',p.rk) from p where p.driver=u),jsonb_build_object('pts',0,'rk',null)),
  'top',coalesce((select jsonb_agg(jsonb_build_object('rk',p.rk,'n',split_part(btrim(d.name),' ',1),'pl',right(d.plate,3),'pts',p.pts,'me',p.driver=u) order by p.rk)
   from p join ur.drivers d on d.id=p.driver where p.rk<=10),'[]')) $$;

-- للكابتن: نقاطه وترتيبه وأول 10 بمحافظته، والجوائز، وجوائزه السابقة
create or replace function public.ur_contest() returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=ur.uid(); dr ur.drivers; c jsonb;
begin
 select * into dr from ur.drivers where id=u;
 if dr.id is null or dr.status<>'approved' then raise exception 'driver'; end if;
 perform ur.cclose(); c:=(select contest from ur.config where id=1);
 return jsonb_build_object('city',dr.city,'prizes',c,
  'b',ur.cboard('b',ur.cperiod('b',now()),dr.city,u),'m',ur.cboard('m',ur.cperiod('m',now()),dr.city,u),
  'wins',coalesce((select jsonb_agg(jsonb_build_object('k',w.kind,'p0',w.p0,'place',w.place,'pts',w.pts,'days',w.days,'prize',w.prize,'paid',w.paid) order by w.p0 desc)
   from(select * from ur.contest_wins where driver=u order by p0 desc limit 12) w),'[]')); end $$;

-- للمدير: الجوائز، المتصدرين هسا بكل محافظة، والفائزين
create or replace function public.ur_admin_contest() returns jsonb language plpgsql security definer set search_path='' as $$
begin perform ur.admin(); perform ur.cclose();
 return jsonb_build_object('prizes',(select contest from ur.config where id=1),
  'b',jsonb_build_object('end',upper(ur.cperiod('b',now())),'lead',coalesce((select jsonb_agg(z) from(select jsonb_build_object('city',x.city,'rk',x.rk,'n',x.name,'ph',x.phone,'pl',x.plate,'pts',x.pts) z from(
    select d.city,d.name,d.phone,d.plate,p.pts,row_number() over(partition by d.city order by p.pts desc,p.driver) rk from ur.cpts(ur.cperiod('b',now())) p join ur.drivers d on d.id=p.driver where p.pts>0 and d.status='approved') x where x.rk<=3 order by x.city,x.rk) q),'[]')),
  'm',jsonb_build_object('end',upper(ur.cperiod('m',now())),'lead',coalesce((select jsonb_agg(z) from(select jsonb_build_object('city',x.city,'rk',x.rk,'n',x.name,'ph',x.phone,'pl',x.plate,'pts',x.pts) z from(
    select d.city,d.name,d.phone,d.plate,p.pts,row_number() over(partition by d.city order by p.pts desc,p.driver) rk from ur.cpts(ur.cperiod('m',now())) p join ur.drivers d on d.id=p.driver where p.pts>0 and d.status='approved') x where x.rk<=3 order by x.city,x.rk) q),'[]')),
  'wins',coalesce((select jsonb_agg(jsonb_build_object('id',w.id,'k',w.kind,'p0',w.p0,'p1',w.p1,'city',w.city,'place',w.place,'pts',w.pts,'days',w.days,'prize',w.prize,'paid',w.paid,'n',d.name,'ph',d.phone,'pl',d.plate) order by w.p0 desc,w.city,w.place)
   from(select * from ur.contest_wins order by p0 desc limit 90) w join ur.drivers d on d.id=w.driver),'[]')); end $$;

create or replace function public.ur_admin_contest_set(p jsonb) returns void language plpgsql security definer set search_path='' as $$
declare k text; i int; o jsonb:='{}'; h0 int; h1 int;
begin perform ur.admin();
 h0:=coalesce((p->'h'->>0)::int,(select (contest->'h'->>0)::int from ur.config where id=1),7);
 h1:=coalesce((p->'h'->>1)::int,(select (contest->'h'->>1)::int from ur.config where id=1),18);
 if h0 not between 0 and 23 or h1 not between 1 and 24 or h0>=h1 then raise exception 'hours'; end if;
 o:=jsonb_build_object('h',jsonb_build_array(h0,h1));
 o:=o||jsonb_build_object('on',jsonb_build_object('d',coalesce((p->'on'->>'d')::boolean,ur.con('d')),'c',ur.con('c')),
  'st',jsonb_build_object('d',case when p->'st' ? 'd' then nullif(p->'st'->>'d','') else (select contest->'st'->>'d' from ur.config where id=1) end,'c',(select contest->'st'->>'c' from ur.config where id=1)));
 if (o->'st'->>'d') is not null then perform (o->'st'->>'d')::timestamptz; end if;
 if coalesce((p->'min'->>'b')::int,0) not between 0 and 100000 or coalesce((p->'min'->>'m')::int,0) not between 0 and 100000 then raise exception 'min'; end if;
 foreach k in array array['b','m'] loop
  if jsonb_typeof(p->k)<>'array' or jsonb_array_length(p->k)<>3 then raise exception 'contest'; end if;
  o:=o||jsonb_build_object(k,'[]'::jsonb);
  for i in 0..2 loop
   if coalesce((p->k->i->>'d')::int,-1) not between 0 and 60 then raise exception 'contest'; end if;
   o:=jsonb_set(o,array[k],(o->k)||jsonb_build_array(jsonb_build_object('d',(p->k->i->>'d')::int,'t',ur.txt(p->k->i->>'t',60))));
  end loop; end loop;
 update ur.config set contest=o||jsonb_build_object('min',jsonb_build_object('b',coalesce((p->'min'->>'b')::int,(select (contest->'min'->>'b')::int from ur.config where id=1),0),'m',coalesce((p->'min'->>'m')::int,(select (contest->'min'->>'m')::int from ur.config where id=1),0),'c',coalesce((select (contest->'min'->>'c')::int from ur.config where id=1),0)))||jsonb_build_object('c',coalesce((select contest->'c' from ur.config where id=1),'[{"t":""},{"t":""},{"t":""}]'::jsonb)) where id=1; end $$;

create or replace function public.ur_admin_contest_paid(p_id bigint,p_paid boolean) returns void language plpgsql security definer set search_path='' as $$
begin perform ur.admin(); update ur.contest_wins set paid=coalesce(p_paid,false) where id=p_id; end $$;


-- ===== جوائز الزبائن: مسابقة شهرية بكل محافظة =====
-- رحلة مكتملة +10، تقييم السايق بعد الرحلة +2، صديق دعيته وكمّل أول رحلة +30، إلغاء بعد ما قبل السايق -5
update ur.config set contest=contest||'{"c":[{"t":""},{"t":""},{"t":""}]}' where id=1 and not contest ? 'c';
alter table ur.people add column if not exists ref text;
create unique index if not exists ur_people_ref on ur.people(ref) where ref is not null;
create table if not exists ur.refs(friend uuid primary key references auth.users on delete cascade, inviter uuid not null references auth.users on delete cascade, at timestamptz not null default now(), check(friend<>inviter));
create index if not exists ur_refs_inv on ur.refs(inviter);
create table if not exists ur.cust_wins(
 id bigserial primary key, p0 timestamptz not null, p1 timestamptz not null, city text not null,
 place int not null check(place between 1 and 3), customer uuid not null references auth.users on delete cascade,
 pts int not null, prize text not null default '', paid boolean not null default false, at timestamptz not null default now(),
 unique(p0,city,place));
alter table ur.refs enable row level security; alter table ur.cust_wins enable row level security;
revoke all on ur.refs, ur.cust_wins from public, anon, authenticated;
revoke all on sequence ur.cust_wins_id_seq from public, anon, authenticated;

-- المحافظة = محافظة السواقين اللي ركب وياهم أكثر شي بهذا الشهر
create or replace function ur.cpc(r tstzrange) returns table(customer uuid,pts int,city text) language sql stable set search_path='' as $$
 with d as(select o.customer,o.driver,o.km,o.star_d,
   row_number() over(partition by o.customer,o.driver,(o.ended_at at time zone 'Asia/Baghdad')::date order by o.ended_at,o.id) rn
   from ur.orders o where o.status='done' and o.customer is not null and o.driver is not null and o.customer<>o.driver
    and o.ended_at is not null and o.ended_at<@r and ur.con('c') and o.ended_at>=ur.cst('c')),
 t as(select * from d where coalesce(d.km,0)>=1 and d.rn<=2),
 g as(select t.customer,10+case when t.star_d is not null then 2 else 0 end p from t
  union all select f.inviter,30 from ur.refs f join lateral(select o.ended_at from ur.orders o where o.customer=f.friend and o.status='done'
    and o.driver is not null and o.driver<>f.inviter and coalesce(o.km,0)>=1 order by o.ended_at limit 1) x on true where x.ended_at<@r and ur.con('c') and x.ended_at>=ur.cst('c')
  union all select o.customer,-5 from ur.orders o where o.status='cancelled' and not coalesce(o.by_driver,false)
    and o.accepted_at is not null and o.customer is not null and coalesce(o.ended_at,o.accepted_at)<@r and ur.con('c') and coalesce(o.ended_at,o.accepted_at)>=ur.cst('c')),
 cc as(select t.customer,mode() within group(order by dr.city) city from t join ur.drivers dr on dr.id=t.driver group by t.customer)
 select g.customer,greatest(sum(g.p),0)::int,cc.city from g join cc on cc.customer=g.customer
  join ur.people pe on pe.id=g.customer and not pe.blocked group by g.customer,cc.city $$;

create or replace function ur.ccclose() returns void language plpgsql security definer set search_path='' as $$
declare r tstzrange:=ur.cperiod('m',now()); i int; c jsonb:=(select contest from ur.config where id=1);
begin
 for i in 1..3 loop
  r:=ur.cperiod('m',lower(r)-interval '1 second');
  continue when upper(r)<=timestamptz '2026-12-26 00:00+03';
  insert into ur.contest_done values('c',lower(r)) on conflict do nothing;
  continue when not found;
  insert into ur.cust_wins(p0,p1,city,place,customer,pts,prize)
   select lower(r),upper(r),x.city,x.rk,x.customer,x.pts,coalesce(c->'c'->(x.rk::int-1)->>'t','')
   from(select p.city,p.customer,p.pts,row_number() over(partition by p.city order by p.pts desc,p.customer) rk from ur.cpc(r) p where p.pts>0 and p.pts>=coalesce((c->'min'->>'c')::int,0)) x where x.rk<=3;
 end loop; end $$;

create or replace function ur.refcode() returns text language plpgsql volatile set search_path='' as $$
declare k text; a text:='ABCDEFGHJKLMNPQRSTUVWXYZ23456789'; i int;
begin loop k:=''; for i in 1..6 loop k:=k||substr(a,1+floor(random()*length(a))::int,1); end loop;
 exit when not exists(select 1 from ur.people where ref=k); end loop; return k; end $$;

create or replace function ur.refme(u uuid) returns jsonb language plpgsql security definer set search_path='' as $$
declare k text;
begin select ref into k from ur.people where id=u;
 if k is null and exists(select 1 from ur.people where id=u) then k:=ur.refcode(); update ur.people set ref=k where id=u; end if;
 return jsonb_build_object('code',k,
  'done',(select count(*) from ur.refs f where f.inviter=u and exists(select 1 from ur.orders o where o.customer=f.friend and o.status='done' and o.driver<>u and coalesce(o.km,0)>=1)),
  'wait',(select count(*) from ur.refs f where f.inviter=u and not exists(select 1 from ur.orders o where o.customer=f.friend and o.status='done' and o.driver<>u and coalesce(o.km,0)>=1)),
  'used',exists(select 1 from ur.refs where friend=u),
  'can',not exists(select 1 from ur.refs where friend=u) and not exists(select 1 from ur.orders where customer=u and status='done')); end $$;

-- الصديق يكتب كود اللي دعاه، قبل أول رحلة إله بس
create or replace function public.ur_ref_use(p_code text) returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=ur.uid(); k text:=upper(regexp_replace(coalesce(p_code,''),'[^A-Za-z0-9]','','g')); inv uuid;
begin
 if not exists(select 1 from ur.people where id=u and not blocked) then raise exception 'login'; end if;
 select id into inv from ur.people where ref=k and k<>'';
 if inv is null then raise exception 'code'; end if;
 if inv=u then raise exception 'self'; end if;
 if exists(select 1 from ur.refs where friend=u) then raise exception 'used'; end if;
 if exists(select 1 from ur.orders where customer=u and status='done') then raise exception 'old'; end if;
 insert into ur.refs(friend,inviter) values(u,inv);
 return ur.refme(u); end $$;

-- للزبون: نقاطه وترتيبه بمحافظته، الجوائز، أول 10، كود الدعوة، وجوائزه
create or replace function public.ur_cust_contest() returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=ur.uid(); r tstzrange:=ur.cperiod('m',now()); cty text;
begin
 if not exists(select 1 from ur.people where id=u) then raise exception 'login'; end if;
 perform ur.ccclose();
 select p.city into cty from ur.cpc(r) p where p.customer=u;
 return jsonb_build_object('city',cty,'start',lower(r),'end',upper(r),'prizes',(select contest->'c' from ur.config where id=1),'min',(select coalesce((contest->'min'->>'c')::int,0) from ur.config where id=1),'on',ur.con('c'),'st',(select contest->'st'->'c' from ur.config where id=1),'ref',ur.refme(u),
  'board',(with p as(select x.customer,x.pts,row_number() over(order by x.pts desc,x.customer) rk from ur.cpc(r) x where x.city=cty and x.pts>0)
   select jsonb_build_object('n',(select count(*) from p),
    'me',coalesce((select jsonb_build_object('pts',p.pts,'rk',p.rk) from p where p.customer=u),jsonb_build_object('pts',coalesce((select x.pts from ur.cpc(r) x where x.customer=u),0),'rk',null)),
    'top',coalesce((select jsonb_agg(jsonb_build_object('rk',p.rk,'n',split_part(btrim(pe.name),' ',1),'ph',right(regexp_replace(pe.phone,'[^0-9]','','g'),2),'pts',p.pts,'me',p.customer=u) order by p.rk)
     from p join ur.people pe on pe.id=p.customer where p.rk<=10),'[]'))),
  'wins',coalesce((select jsonb_agg(jsonb_build_object('p0',w.p0,'place',w.place,'pts',w.pts,'prize',w.prize,'paid',w.paid) order by w.p0 desc)
   from(select * from ur.cust_wins where customer=u order by p0 desc limit 12) w),'[]')); end $$;

create or replace function public.ur_admin_cust() returns jsonb language plpgsql security definer set search_path='' as $$
declare r tstzrange:=ur.cperiod('m',now());
begin perform ur.admin(); perform ur.ccclose();
 return jsonb_build_object('on',ur.con('c'),'st',(select contest->'st'->'c' from ur.config where id=1),'prizes',(select contest->'c' from ur.config where id=1),'min',(select coalesce((contest->'min'->>'c')::int,0) from ur.config where id=1),'end',upper(r),
  'lead',coalesce((select jsonb_agg(z) from(select jsonb_build_object('city',x.city,'rk',x.rk,'n',pe.name,'ph',pe.phone,'pts',x.pts) z from(
    select p.city,p.customer,p.pts,row_number() over(partition by p.city order by p.pts desc,p.customer) rk from ur.cpc(r) p where p.pts>0) x
    join ur.people pe on pe.id=x.customer where x.rk<=3 order by x.city,x.rk) q),'[]'),
  'wins',coalesce((select jsonb_agg(jsonb_build_object('id',w.id,'p0',w.p0,'p1',w.p1,'city',w.city,'place',w.place,'pts',w.pts,'prize',w.prize,'paid',w.paid,'n',pe.name,'ph',pe.phone) order by w.p0 desc,w.city,w.place)
   from(select * from ur.cust_wins order by p0 desc limit 90) w join ur.people pe on pe.id=w.customer),'[]')); end $$;

drop function if exists public.ur_admin_cust_set(jsonb);
drop function if exists public.ur_admin_cust_set(jsonb,int);
create or replace function public.ur_admin_cust_set(p jsonb,p_min int default null,p_on boolean default null,p_st text default null) returns void language plpgsql security definer set search_path='' as $$
declare i int; o jsonb:='[]';
begin perform ur.admin();
 if p_on is not null then update ur.config set contest=jsonb_set(contest,'{on}',coalesce(contest->'on','{}')||jsonb_build_object('c',p_on)) where id=1; end if;
 if p_st is not null then if p_st<>'' then perform p_st::timestamptz; end if; update ur.config set contest=jsonb_set(contest,'{st}',coalesce(contest->'st','{}')||jsonb_build_object('c',nullif(p_st,''))) where id=1; end if;
 if p_min is not null and p_min not between 0 and 100000 then raise exception 'min'; end if;
 if p_min is not null then update ur.config set contest=jsonb_set(contest,'{min}',coalesce(contest->'min','{}')||jsonb_build_object('c',p_min)) where id=1; end if;
 if jsonb_typeof(p)<>'array' or jsonb_array_length(p)<>3 then raise exception 'contest'; end if;
 for i in 0..2 loop o:=o||jsonb_build_array(jsonb_build_object('t',ur.txt(p->i->>'t',60))); end loop;
 update ur.config set contest=jsonb_set(contest,'{c}',o) where id=1; end $$;

create or replace function public.ur_admin_cust_paid(p_id bigint,p_paid boolean) returns void language plpgsql security definer set search_path='' as $$
begin perform ur.admin(); update ur.cust_wins set paid=coalesce(p_paid,false) where id=p_id; end $$;


-- ===== إشعار الفائزين: يطلع مرة وحدة أول ما يفتح التطبيق =====
alter table ur.contest_wins add column if not exists seen boolean not null default false;
alter table ur.cust_wins add column if not exists seen boolean not null default false;
create or replace function public.ur_news() returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=ur.uid();
begin perform ur.cclose(); perform ur.ccclose();
 return coalesce((select jsonb_agg(x order by x->>'p0' desc) from(
   select jsonb_build_object('who','d','k',w.kind,'p0',w.p0,'place',w.place,'pts',w.pts,'days',w.days,'prize',w.prize) x from ur.contest_wins w where w.driver=u and not w.seen
   union all select jsonb_build_object('who','c','k','m','p0',w.p0,'place',w.place,'pts',w.pts,'days',0,'prize',w.prize) from ur.cust_wins w where w.customer=u and not w.seen) q),'[]'); end $$;
create or replace function public.ur_news_seen() returns void language plpgsql security definer set search_path='' as $$
declare u uuid:=ur.uid();
begin update ur.contest_wins set seen=true where driver=u and not seen; update ur.cust_wins set seen=true where customer=u and not seen; end $$;


-- ===== شارة الكابتن المميز: تطلع للزبون يم اسم السايق =====
create or replace function ur.dbadge(d uuid) returns text language sql stable set search_path='' as $$
 select case when exists(select 1 from ur.contest_wins w where w.driver=d and w.place=1 and w.p1>now()-interval '45 days') then 'بطل المسابقة'
  when exists(select 1 from ur.contest_wins w where w.driver=d and w.p1>now()-interval '45 days') then 'من أفضل الكباتن'
  when (select count(o.star_d)>=10 and avg(o.star_d)>=4.8 from ur.orders o where o.driver=d and o.star_d is not null) then 'كابتن مميز' end $$;
do $$ declare q text:=pg_get_functiondef('ur.view(ur.orders,uuid,bigint)'::regprocedure); begin
 if position('ur.dbadge' in q)=0 then
  if position('''hd'',d.hd,' in q)=0 then raise exception 'view anchor'; end if;
  execute replace(q,'''hd'',d.hd,','''hd'',d.hd,''badge'',ur.dbadge(d.id),');
 end if; end $$;


-- ===== إشعارات من المدير للزبائن والكباتن =====
create table if not exists ur.msgs(id bigint generated always as identity primary key, aud text not null check(aud in('all','d','c')), title text not null, body text not null default '', at timestamptz not null default now());
alter table ur.msgs enable row level security;
revoke all on ur.msgs from public, anon, authenticated;
create or replace function public.ur_msgs(p_after bigint) returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=ur.uid(); isd boolean:=exists(select 1 from ur.drivers where id=u and status='approved');
begin return coalesce((select jsonb_agg(jsonb_build_object('id',m.id,'t',m.title,'b',m.body,'at',m.at) order by m.id) from(
  select * from ur.msgs m where m.id>coalesce(p_after,0) and m.at>now()-interval '7 days'
   and(m.aud='all' or(m.aud='d' and isd) or(m.aud='c' and not isd)) order by m.id desc limit 5) m),'[]'); end $$;
create or replace function public.ur_admin_msg_send(p_aud text,p_title text,p_body text) returns bigint language plpgsql security definer set search_path='' as $$
declare i bigint; t text:=ur.txt(p_title,60); b text:=ur.txt(p_body,300);
begin perform ur.admin();
 if p_aud not in('all','d','c') or length(t)<2 then raise exception 'msg'; end if;
 if (select count(*) from ur.msgs where at>now()-interval '1 hour')>=10 then raise exception 'many'; end if;
 insert into ur.msgs(aud,title,body) values(p_aud,t,b) returning id into i; return i; end $$;
create or replace function public.ur_admin_msgs() returns jsonb language plpgsql security definer set search_path='' as $$
begin perform ur.admin();
 return coalesce((select jsonb_agg(jsonb_build_object('id',m.id,'aud',m.aud,'t',m.title,'b',m.body,'at',m.at) order by m.id desc) from(select * from ur.msgs order by id desc limit 30) m),'[]'); end $$;
create or replace function public.ur_admin_msg_del(p_id bigint) returns void language plpgsql security definer set search_path='' as $$
begin perform ur.admin(); delete from ur.msgs where id=p_id; end $$;

do $$ declare f regprocedure; begin
 for f in select p.oid::regprocedure from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='ur' or(n.nspname='public' and p.proname like 'ur\_%') loop
  execute format('revoke all on function %s from public, anon, authenticated',f);
  if f::text not like 'ur.%' then execute format('grant execute on function %s to authenticated',f); end if; end loop; end $$;
notify pgrst,'reload schema';
select 'المسابقات والإشعارات جاهزة' as "النتيجة";
