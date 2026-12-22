// Optional WebView display-mode simulation. No manifest, registration or storage changes.
(()=>{
  const native=window.matchMedia.bind(window);
  const mode=/\(\s*display-mode\s*:\s*(standalone|browser|minimal-ui|fullscreen|window-controls-overlay|picture-in-picture)\s*\)/gi;
  window.matchMedia=function(query){
    const source=String(query);
    const mapped=source.replace(mode,(_,value)=>value.toLowerCase()==='standalone'?'(min-width: 0px)':'(max-width: -1px)');
    const result=native(mapped);
    if(mapped!==source){
      try{Object.defineProperty(result,'media',{value:source,configurable:true});}catch{}
    }
    return result;
  };
  try{Object.defineProperty(navigator,'standalone',{configurable:true,value:true});}catch{}
})();
