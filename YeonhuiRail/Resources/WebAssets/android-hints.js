// Android profiles on hosts without Android WebView's native UserAgentMetadata.
// Only the selected model and browser fields are exposed on a JS request.
(profile=>{
  const {model,mobile,platformVersion,fullVersionList,uaFullVersion}=profile;
  const brands=fullVersionList.map(({brand,version})=>({brand,version:version.split('.')[0]}));
  const basic=()=>({platform:'Android',mobile,brands:brands.map(item=>({...item}))});
  const data={...basic(),toJSON:basic,async getHighEntropyValues(keys){
    const result=basic(),extra={model,platformVersion,uaFullVersion,fullVersionList:fullVersionList.map(item=>({...item}))};
    for(const key of keys)if(Object.prototype.hasOwnProperty.call(extra,key))result[key]=extra[key];
    return result;
  }};
  Object.defineProperty(navigator,'userAgentData',{configurable:true,value:data});
})(RAIL_ANDROID_HINTS);
