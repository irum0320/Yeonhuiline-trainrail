'use strict';
// Local diagnostic page only. This module reads browser APIs and never overrides them.
(function(){
  const labels={kind:'기기 종류',name:'분류 이름',os:'운영체제',ver:'OS 버전',browser:'브라우저',app:'독립 실행',model:'모델',screen:'화면 크기',touch:'최대 터치'};
  const $=id=>document.getElementById(id);
  function describe(ua,h,screen,touch,app,platform){
    const capture=(regex)=>ua.match(regex)?.[1]||'';
    const ios=/iPhone|iPad|iPod/.test(ua)||(/Macintosh/.test(ua)&&touch>1);
    const android=/Android/.test(ua);
    const os=ios?'iOS':android?'Android':/Windows NT/.test(ua)?'Windows':/Macintosh/.test(ua)?'macOS':/CrOS/.test(ua)?'ChromeOS':/Linux/.test(ua)?'Linux':platform||'';
    const av=capture(/Android\s+([\d.]+)/);
    const hinted=os===platform&&h.platformVersion;
    let ver=ios?capture(/(?:CPU (?:iPhone )?OS|iPhone OS) ([\d_]+)/).replace(/_/g,'.'):
      android?(hinted?hinted.split('.')[0]:av):os==='Windows'?(hinted?(parseInt(hinted,10)>=13?'11':parseInt(hinted,10)>0?'10':''):''):
      hinted||capture(/Mac OS X ([\d_]+)/).replace(/_/g,'.');
    const agentModel=android?capture(/Android\s+[\d.]+;\s*(?:[a-z]{2}-[A-Z]{2};\s*)?([^;)]+)/).split(' Build/')[0].trim():'';
    const model=(os===platform&&h.model)||(agentModel==='K'||agentModel==='wv'?'':agentModel);
    const browsers=[[/KAKAOTALK/i,'카카오톡'],[/NAVER\(/i,'네이버'],[/SamsungBrowser\//,'삼성 인터넷'],[/Edg(?:A|iOS)?\//,'Edge'],[/FxiOS|Firefox\//,'Firefox'],[/OPR\//,'Opera'],[/;\s*wv\)/,'Android WebView'],[/Chrome\/|CriOS\//,'Chrome'],[/Version\/.+Safari\//,'Safari']];
    const browser=browsers.find(([re])=>re.test(ua))?.[1]||(ios?'iOS 웹뷰':'');
    const kind=ios?(/iPhone|iPod/.test(ua)?'phone':'tablet'):android?
      (/Mobile/i.test(ua)||Math.min(screen.width,screen.height)<600&&touch>0?'phone':'tablet'):
      /Mobile/i.test(ua)?'phone':'computer';
    const name=ios?(kind==='phone'?'iPhone':'iPad'):((os+(os==='Windows'&&ver?' '+ver:'')+' '+({phone:'폰',tablet:'태블릿',computer:'PC'})[kind]).trim());
    const info={kind,name,os,ver,browser,app,model,screen:screen.width+'×'+screen.height,touch};
    const wv=capture(/Chrome\/([\d.]+)/);
    if(browser==='Android WebView'&&wv)info.webView=wv;
    return info;
  }
  if(typeof module!=='undefined'){module.exports=describe;return;}
  if($('verification')){window.describeRailDevice=describe;return;}
  let current,revision=0;
  const write=(el,str)=>el.appendChild(document.createTextNode(str));
  async function measure(){
    const id=++revision,n=navigator,ua=n.userAgent,api=n.userAgentData;
    let h={};
    try{if(api?.getHighEntropyValues)h=await api.getHighEntropyValues(['model','platformVersion']);}catch{}
    if(id!==revision)return;
    const app=!!(n.standalone||matchMedia('(display-mode: standalone)').matches||matchMedia('(display-mode: minimal-ui)').matches);
    const touch=Number.isInteger(n.maxTouchPoints)?n.maxTouchPoints:null;
    current=describe(ua,h,screen,touch,app,api?.platform||'');
    const source={kind:'추정',name:'추정',os:'추정',ver:current.os===api?.platform&&h.platformVersion?'브라우저 힌트':'추정',browser:'추정',model:h.model&&h.model===current.model?'브라우저 힌트':'User-Agent',app:'표시 모드',screen:'CSS 픽셀',touch:'동시 터치 수'};
    const rows=$('deviceRows');rows.replaceChildren();
    for(const [key,label] of Object.entries(labels)){
      const tr=document.createElement('tr'),th=document.createElement('th'),td=document.createElement('td');
      th.scope='row';write(th,label);write(th.appendChild(document.createElement('small')),key);
      const v=current[key],empty=v===null||v==='';
      write(td,empty?'제공 안 됨':key==='app'?(v?'예':'아니요'):String(v));
      if(!empty)write(td.appendChild(document.createElement('small')),source[key]);
      tr.append(th,td);rows.append(tr);
    }
    $('agent').textContent=ua;
    $('hints').textContent=api?'브라우저 힌트 · '+(api.platform||'—')+' '+(h.platformVersion||'')+' / 모델 '+(h.model||'제공 안 됨'):'이 웹뷰는 브라우저 힌트를 제공하지 않습니다.';
    $('dimensions').textContent='화면 배율 '+devicePixelRatio+'배 · 현재 표시 영역 '+innerWidth+'×'+innerHeight+' CSS px'+(current.webView?' · WebView 표기 '+current.webView:'');
    $('copyText').hidden=true;
  }
  $('measure').onclick=measure;
  $('copyInfo').onclick=async()=>{
    if(!current)return;
    const text=JSON.stringify(current,null,2);
    try{
      await navigator.clipboard.writeText(text);
      $('copyState').textContent='기기 정보 JSON을 복사했습니다.';
    }catch{
      const area=$('copyText');area.value=text;area.hidden=false;area.focus();area.select();
      $('copyState').textContent='선택한 글을 길게 누르거나 Ctrl+C로 복사하세요.';
    }
  };
  let timer;
  window.addEventListener('resize',()=>{clearTimeout(timer);timer=setTimeout(measure,200);});
  measure();
})();
