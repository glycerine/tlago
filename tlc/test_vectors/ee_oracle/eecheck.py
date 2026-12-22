"""Reference oracle for  Impl => \\EE hidden : Abs  (safety, finite graphs).
usage: eecheck.py impl.dot abs.dot vis1,vis2,...   (dots from TLC -dump dot)"""
import re,sys
from collections import deque,defaultdict
TOK=re.compile(r'\s*("(?:[^"\\]|\\.)*"|<<|>>|\|->|:>|@@|\.\.|[\[\]{}(),]|-?\w+)')
def canon(t,_c={}):
    """Order-independent form of a printed TLC value (record fields, sets, functions)."""
    if t in _c: return _c[t]
    T=[];p=0;tt=t.strip()
    while p<len(tt):
        m=TOK.match(tt,p)
        if not m: raise ValueError(tt[p:p+40])
        T.append(m[1]);p=m.end()
    i=0
    def val():
        nonlocal i
        x=T[i];i+=1
        if x=='<<': r='<<'+','.join(seq('>>'))+'>>'
        elif x=='{': r='{'+','.join(sorted(seq('}')))+'}'
        elif x=='[':
            fs=[]
            while T[i]!=']':
                k=T[i];assert T[i+1]=='|->';i+=2;fs.append(k+'|->'+val())
                if T[i]==',': i+=1
            i+=1;r='['+','.join(sorted(fs))+']'
        elif x=='(':
            fs=[]
            while T[i]!=')':
                k=val();assert T[i]==':>';i+=1;fs.append(k+':>'+val())
                if T[i]=='@@': i+=1
            i+=1;r='('+'@@'.join(sorted(fs))+')'
        else: r=x
        if i<len(T) and T[i]=='..': i+=1;r+='..'+T[i];i+=1
        return r
    def seq(end):
        nonlocal i
        o=[]
        while T[i]!=end:
            o.append(val())
            if T[i]==',': i+=1
        i+=1;return o
    r=val();assert i==len(T),t
    _c[t]=r;return r
def load(f,vis):
    st,init,succ={},[],defaultdict(set)
    for ln in open(f,encoding='utf8'):
        m=re.match(r'(-?\d+) -> (-?\d+)',ln)
        if m: succ[m[1]].add(m[2]); continue
        m=re.match(r'(-?\d+) \[label="((?:[^"\\]|\\.)*)"(,style = filled)?',ln)
        if m:
            txt=m[2].replace('\\\\','\\').replace('\\n','\n').replace('\\"','"')
            d={k:' '.join(v.split()) for k,v in re.findall(r'(?:^|\n)(?:/\\ )?(\w+) = (.*?)(?=\n/\\ \w+ = |\Z)',txt,re.S)}
            miss=[v for v in vis if v not in d]
            if miss: sys.exit(f'{f}: no variable {miss} in {txt[:200]}')
            st[m[1]]=tuple(canon(d[v]) for v in vis)
            if m[3]: init.append(m[1])
    if not st or not init: sys.exit(f'{f}: empty graph')
    return st,init,succ
def check(a,b,vis):
    I,ii,IS=load(a,vis); A,ai,AS=load(b,vis)
    def close(K):
        K=set(K);q=list(K)
        while q:
            k=q.pop()
            for t in AS[k]:
                if A[t]==A[k] and t not in K: K.add(t);q.append(t)
        return frozenset(K)
    par={};q=deque();mx=0
    def push(n,p):
        nonlocal mx
        if n not in par: par[n]=p;q.append(n);mx=max(mx,len(n[1]))
        return n
    def fail(n):
        tr=[]
        while n: tr.append(I[n[0]]);n=par[n]
        return tr[::-1]
    for s in ii:
        n=push((s,close(k for k in ai if A[k]==I[s])),None)
        if not n[1]: return False,fail(n),len(I),len(A),len(par),mx
    memo={}
    while q:
        n=q.popleft();s,K=n
        for t in IS[s]:
            if I[t]==I[s]: K2=K
            else:
                key=(K,I[t])
                if key not in memo: memo[key]=close(x for k in K for x in AS[k] if A[x]==I[t])
                K2=memo[key]
            m=push((t,K2),n)
            if not K2: return False,fail(m),len(I),len(A),len(par),mx
    return True,None,len(I),len(A),len(par),mx
if __name__=='__main__':
    vis=sys.argv[3].split(',')
    ok,tr,i,a,p,mx=check(sys.argv[1],sys.argv[2],vis)
    print('HOLDS' if ok else 'FAILS',f'impl={i} abs={a} pairs={p} max|K|={mx}')
    if tr:
        for x in tr: print('   ',x)
