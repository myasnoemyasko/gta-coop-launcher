using System;
using System.IO;
using System.Drawing;
using System.Windows.Forms;
using Microsoft.Web.WebView2.WinForms;
using Microsoft.Web.WebView2.Core;
public class HeroVideo : WebView2 {
 Timer watchdog=new Timer{Interval=25000};
 bool ready;
 public HeroVideo(){
    DefaultBackgroundColor=Color.FromArgb(30,38,57);
    TabStop=false;
    watchdog.Tick+=delegate{if(!ready)Dispose();};
    Disposed+=delegate{watchdog.Dispose();};
    VisibleChanged+=delegate{if(ready&&CoreWebView2!=null)CoreWebView2.PostWebMessageAsString(Visible?"play":"pause");};
 }
 Label line;
 public void StartVideo(Label label,Button play){
   line=label;
   Action layout=()=>{
     if(IsDisposed)return;
     var old=Region;
     var shape=new Region(ClientRectangle);
     shape.Exclude(play.Bounds);
     Region=shape;if(old!=null)old.Dispose();
   };
   SizeChanged+=delegate{layout();};layout();
   label.TextChanged+=delegate{if(ready&&!IsDisposed)CoreWebView2.PostWebMessageAsString("line"+label.Text);};
   StartBrowser();
 }
 async void StartBrowser(){
  try{
    watchdog.Start();
    var dir=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"GTACoopLauncher","VideoProfile");
    var env=await CoreWebView2Environment.CreateAsync(null,dir);
    if(IsDisposed)return;
    await EnsureCoreWebView2Async(env);
    if(IsDisposed)return;
    var web=CoreWebView2;
    web.Settings.AreDefaultContextMenusEnabled=false;
    web.Settings.AreDevToolsEnabled=false;
    web.Settings.AreBrowserAcceleratorKeysEnabled=false;
    web.IsMuted=true;
    ZoomFactor=1;
    web.NewWindowRequested+=(s,e)=>{e.Handled=true;};
    web.PermissionRequested+=(s,e)=>{e.State=CoreWebView2PermissionState.Deny;};
    web.SetVirtualHostNameToFolderMapping("launcher.gtacoop.local",Path.Combine(Path.GetDirectoryName(typeof(HeroVideo).Assembly.Location),"banner"),CoreWebView2HostResourceAccessKind.Deny);
    const string page="https://launcher.gtacoop.local/index.html";
    web.NavigationStarting+=(s,e)=>{if(e.Uri!=page)e.Cancel=true;};
    web.WebMessageReceived+=(s,e)=>{
      if(e.Source!=page||IsDisposed)return;
      var msg=e.TryGetWebMessageAsString();
      if(msg=="playing"){ready=true;watchdog.Stop();web.PostWebMessageAsString("line"+line.Text);if(!Visible)web.PostWebMessageAsString("pause");}
      if(msg=="error")BeginInvoke((Action)(()=>Dispose()));
    };
    web.Navigate(page);
  }catch{if(!IsDisposed)Dispose();}
 }
}
