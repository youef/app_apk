/* Al Ezz TV customer authentication. Never stores passwords or admin secrets. */
(function () {
  "use strict";
  var API = "https://app-apk-oquy.onrender.com/customer-auth/";
  var SB = window.ALEZZ_CONFIG.supabaseUrl.replace(/\/+$/, "");
  var KEY = window.ALEZZ_CONFIG.publishableKey;
  var STORE_KEY = "alezz.customer.session.v1";
  var session = null, verified = false, pending = null, refreshPending = null;
  var generation = 0;

  function saved() {
    try { var x = JSON.parse(localStorage.getItem(STORE_KEY) || "null");
      return x && x.access_token && x.refresh_token ? x : null;
    } catch (_) { return null; }
  }
  function save(x) {
    session = x;
    try { localStorage.setItem(STORE_KEY, JSON.stringify(x)); } catch (_) {}
  }
  function clear() {
    session = null; verified = false;
    try { localStorage.removeItem(STORE_KEY); } catch (_) {}
  }
  function request(url, body, token) {
    var headers = {"Content-Type":"application/json"};
    if (token) headers.Authorization = "Bearer " + token;
    return fetch(url, {method:"POST",headers:headers,cache:"no-store",
      body:JSON.stringify(body || {})}).then(function(response) {
        return response.json().catch(function(){return {};}).then(function(data){
          if(!response.ok) {
            var error = new Error(data.error || "تعذر إكمال العملية");
            error.status = response.status;
            throw error;
          }
          return data;
        });
      });
  }
  function refresh() {
    if (refreshPending) return refreshPending;
    if (!session || !session.refresh_token) return Promise.reject(new Error("انتهت الجلسة"));
    var source = session, startedAt = generation;
    var operation = fetch(SB + "/auth/v1/token?grant_type=refresh_token", {
      method:"POST",cache:"no-store",
      headers:{"Content-Type":"application/json","apikey":KEY},
      body:JSON.stringify({refresh_token:source.refresh_token})
    }).then(function(response){
      return response.json().catch(function(){return {};}).then(function(data){
        if(!response.ok) {
          var error = new Error(data.msg || data.message || "تعذر تجديد جلسة الدخول");
          error.status = response.status;
          throw error;
        }
        return data;
      });
    }).then(function(data){
      if(!data.access_token || !data.refresh_token)throw new Error("استجابة تجديد الجلسة غير مكتملة");
      // A refresh finishing after login/logout must never overwrite the new state.
      if(startedAt !== generation || !session || session.refresh_token !== source.refresh_token) return;
      save({access_token:data.access_token,refresh_token:data.refresh_token,
        user_id:source.user_id,username:source.username,
        expires_at:Date.now()+(Number(data.expires_in)||3600)*1000});
    });
    refreshPending = operation.then(function(value){
      if(refreshPending === tracked) refreshPending=null;
      return value;
    },function(error){
      if(refreshPending === tracked) refreshPending=null;
      throw error;
    });
    var tracked = refreshPending;
    return tracked;
  }
  function restore() {
    if (pending) return pending;
    if (!session) session = saved();
    verified = false;
    if (!session) return Promise.resolve(false);
    var startedAt = generation;
    pending = Promise.resolve()
      .then(function(){
        if (Date.now() >= Number(session.expires_at || 0)-90000)return refresh();
      })
      .then(function(){
        if(startedAt !== generation || !session) return false;
        return request(API+"session",{action:"session"},session.access_token);
      })
      .then(function(data){
        if(data === false) return false;
        if(!data.ok || data.user_id !== session.user_id) {
          var error = new Error("انتهت الجلسة");
          error.status = 401;
          throw error;
        }
        session.username=data.username;
        save(session);verified=true;return true;
      })
      .catch(function(error){
        // An older restore may reject after a newer login has completed. It must
        // not change the authentication state belonging to that newer session.
        if(startedAt === generation) {
          verified=false;
          // Only an explicit authentication rejection invalidates stored credentials.
          // Network errors and 5xx responses retain the session for a later retry.
          if(error.status === 400 || error.status === 401 || error.status === 403) clear();
        }
        return false;
      })
      .then(function(valid){
        if(startedAt === generation) pending=null;
        return valid;
      });
    return pending;
  }
  function login(username,password) {
    generation++; pending=null; refreshPending=null; verified=false; session=null;
    return request(API+"login",{username:username,password:password}).then(function(data){
      if (!data.access_token || !data.refresh_token || !data.user_id)throw new Error("تعذّر توثيق الحساب");
      save({access_token:data.access_token,refresh_token:data.refresh_token,
        username:data.username,user_id:data.user_id,
        expires_at:Date.now()+(Number(data.expires_in)||3600)*1000});
      verified=true;return data;
    });
  }
  function logout() {
    generation++; pending=null; refreshPending=null;
    var token=session && session.access_token;
    clear();
    if(token)fetch(SB+"/auth/v1/logout",{
      method:"POST",headers:{"apikey":KEY,"Authorization":"Bearer "+token}
    }).catch(function(){});
    window.location.replace("./#/home");
    window.location.reload();
  }
  window.AlezzCustomerAuth = {
    login:login,restore:restore,logout:logout,
    isAuthenticated:function(){return verified && !!session;},
    getUserId:function(){return session && session.user_id || "";},
    getUsername:function(){return session && session.username || "";}
  };
  window.setInterval(function(){
    if(!verified)return;
    // restore() clears only on explicit 400/401/403; transient failures leave
    // the saved session intact and are retried on the next interval.
    restore();
  },15*60*1000);
})();
