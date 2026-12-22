using System;
using System.IO;
using System.Drawing;
using System.Diagnostics;
using System.Windows.Forms;
using System.Web.Script.Serialization;
using System.Threading.Tasks;
using System.Collections.Generic;
using System.Collections;
using System.Linq;
using Obj=System.Collections.Generic.Dictionary<string,object>;

class Cronos : Form {
    static string Dir = AppDomain.CurrentDomain.BaseDirectory;
    static string Helper = Path.Combine(Dir,"cronos-cli.exe");
    readonly NotifyIcon tray = new NotifyIcon();
    readonly FlowLayoutPanel list = new FlowLayoutPanel();
    readonly Label status = new Label();
    readonly Timer timer = new Timer();
    bool busy, quitting;
    string tab="Accounts";
    static string Get(Obj d,string key){return d!=null && d.ContainsKey(key)?Convert.ToString(d[key]):"";}
    static Obj Map(Obj d,string key){return d!=null && d.ContainsKey(key)?d[key] as Obj:null;}
    static object[] Items(Obj d,string key){
        var list=d!=null && d.ContainsKey(key)?d[key] as IList:null;
        return list==null?new object[0]:list.Cast<object>().ToArray();
    }
    static string Meter(Obj w,string k){
        Obj q=Map(w,k); if(q==null)return "—";
        long t;string reset="";
        if(long.TryParse(Get(q,"resets_at"),out t)){
            var left=DateTimeOffset.FromUnixTimeSeconds(t)-DateTimeOffset.UtcNow;
            reset=left.TotalDays>=1?left.Days+"d "+left.Hours+"h":left.Hours+"h "+left.Minutes+"m";
        }
        return Math.Round(Convert.ToDouble(q["left"]))+"%  "+reset;
    }
    Button ActionButton(string name, Action action,int width){
        var b=new Button{UseMnemonic=false,Text=name,Width=width,Height=33,FlatStyle=FlatStyle.Flat,BackColor=Color.FromArgb(48,51,59),ForeColor=Color.White,Cursor=Cursors.Hand};
        b.FlatAppearance.BorderSize=0;b.Click+=(s,e)=>action();return b;
    }
    void Title(string title,string logo){
        var h=new Label{UseMnemonic=false,Text=(logo==""?"":"      ")+title,Width=388,Height=36,TextAlign=ContentAlignment.MiddleLeft,Font=new Font(Font,FontStyle.Bold)};
        if(logo!=""){
            using(var im=Image.FromFile(Path.Combine(Dir,logo+".png")))h.Image=new Bitmap(im,23,23);
            h.ImageAlign=ContentAlignment.MiddleLeft;
            var bitmap=h.Image;h.Disposed+=(s,e)=>bitmap.Dispose();
        }
        if(logo=="claudecode" || logo=="codex"){
            var band=new FlowLayoutPanel{Width=400,Height=40};
            h.Width=126;
            band.Controls.Add(h);
            foreach(string period in new[]{"5h left","Week left"})band.Controls.Add(new Label{Text=period,Width=118,Height=36,TextAlign=ContentAlignment.MiddleLeft,ForeColor=Color.Silver});
            list.Controls.Add(band);
        }else list.Controls.Add(h);
    }
    void AddMeter(FlowLayoutPanel row,Obj windows,string key,bool stale){
        Obj q=Map(windows,key);
        var box=new Panel{Width=118,Height=34};
        var label=new Label{Text=(stale && q!=null?"~ ":"")+Meter(windows,key),Width=118,Height=25,ForeColor=Color.Gainsboro};
        box.Controls.Add(label);
        if(q!=null){
            double left=Math.Max(0,Math.Min(100,Convert.ToDouble(q["left"])));
            var track=new Panel{Left=0,Top=26,Width=108,Height=4,BackColor=Color.FromArgb(60,63,70)};
            track.Controls.Add(new Panel{Width=(int)(left*1.08),Height=4,BackColor=left<30?Color.Orange:Color.Turquoise});
            box.Controls.Add(track);
        }
        row.Controls.Add(box);
    }
    void Copy(string text,string next="paste into PowerShell"){
        try{Clipboard.SetText(text);status.Text="Copied · "+next;}catch{status.Text="Clipboard unavailable";}
    }
    void Setup(){Process.Start(new ProcessStartInfo(Helper,"setup"){UseShellExecute=true});}
    static string Call(string op){
        using(var p=Process.Start(new ProcessStartInfo(Helper,op){UseShellExecute=false,CreateNoWindow=true,RedirectStandardOutput=true,RedirectStandardError=true})){
            var output=p.StandardOutput.ReadToEnd();var err=p.StandardError.ReadToEnd();p.WaitForExit();
            if(p.ExitCode!=0)throw new Exception(err.Trim());return output;
        }
    }
    void DrawData(Obj d){
        list.SuspendLayout();
        while(list.Controls.Count>0)list.Controls[0].Dispose();
        var nav=new FlowLayoutPanel{Width=405,Height=40};
        nav.Controls.Add(ActionButton("Accounts",()=>{tab="Accounts";LoadData(false);},104));
        if(Get(d,"project")!="")nav.Controls.Add(ActionButton("Cloud & costs",()=>{tab="Cloud";LoadData(false);},115));
        else tab="Accounts";
        nav.Controls.Add(ActionButton("+ Setup",Setup,76));
        nav.Controls.Add(ActionButton("Refresh",()=>LoadData(true),82));list.Controls.Add(nav);
        nav.Controls[tab=="Cloud"?1:0].BackColor=Color.FromArgb(35,90,147);
        if(tab=="Cloud"){
            string id=Get(d,"project");
            bool aws=id.StartsWith("aws:");
            Title(aws?id.Replace(":"," · "):id,aws?"aws":"googlecloud");
            var inv=Map(d,"inventory");
            if(Get(d,"billingOnly")=="True") Title("Billing only · inventory is off","");
            else if(inv==null)Title("Refresh for current VM inventory","");
            else if(Items(inv,"machines").Length==0)Title("No machines · other charges may apply","");
            else foreach(Obj m in Items(inv,"machines"))Title(Get(m,"Name")+"   "+Get(m,"Status"),"");
            list.Controls.Add(ActionButton(aws?"Open AWS billing":"Open Google Cloud billing",()=>Process.Start(aws?"https://console.aws.amazon.com/billing/home#/bills":"https://console.cloud.google.com/billing/linkedaccount?project="+id),270));
        }else{
            var rows=Items(d,"rows");
            var advice=Map(d,"menu");
            if(advice!=null){
                foreach(Obj r in rows)if(Get(r,"provider")=="claude" && Get(r,"profile")==Get(advice,"alias")){
                    list.Controls.Add(ActionButton("Use next   ·   "+Get(r,"profile")+"   ·   "+Get(advice,"text")+" available",()=>Copy(Get(r,"command")),390));
                    list.Controls.Add(ActionButton("Continue conversation",()=>Copy(Get(r,"resume"),"type /exit in your chat, then paste into PowerShell"),390));
                }
            }
            if(rows.Length==0){Title("Welcome to Cronos","");list.Controls.Add(ActionButton("Add a Claude Code or Codex profile",Setup,350));}
            foreach(string provider in new[]{"claude","codex"}){
                bool first=true;
                foreach(Obj row in rows){
                    if(Get(row,"provider")!=provider)continue;
                    if(first){Title((provider=="claude"?"Claude Code":"Codex"),provider=="claude"?"claudecode":"codex");first=false;}
                    var line=new FlowLayoutPanel{Width=400,Height=42};
                    var btn=ActionButton(Get(row,"profile"),()=>Copy(Get(row,"command")),126);
                    var menu=new ContextMenuStrip();
                    if(Get(row,"resume")!="")menu.Items.Add("Continue conversation here",null,(s,e)=>Copy(Get(row,"resume"),"type /exit in your chat, then paste into PowerShell"));
                    menu.Items.Add("Copy login command",null,(s,e)=>Copy(Get(row,"login")));
                    btn.ContextMenuStrip=menu;btn.Disposed+=(s,e)=>menu.Dispose();line.Controls.Add(btn);
                    var w=Map(row,"windows");
                    var info=Get(row,"error");
                    if(info==""){
                        AddMeter(line,w,"session",Get(row,"usage_stale")=="True");
                        AddMeter(line,w,"weekly",Get(row,"usage_stale")=="True");
                    }else line.Controls.Add(new Label{Text=info,Width=236,Height=33,TextAlign=ContentAlignment.MiddleLeft,ForeColor=Color.Silver});
                    list.Controls.Add(line);
                }
            }
        }
        list.ResumeLayout();
    }
    async void LoadData(bool refresh){
        if(busy)return;busy=true;
        try{
            string note="";
            if(refresh){status.Text="Refreshing…";try{await Task.Run(()=>Call("refresh"));}catch(Exception ex){note=ex.Message;}}
            var json=await Task.Run(()=>Call("data"));
            DrawData(new JavaScriptSerializer().Deserialize<Obj>(json));
            status.Text=note!=""?note:"Click to copy · right-click for login · ~ last known";
        }catch(Exception ex){status.Text=ex.Message;}finally{busy=false;}
    }
    void Reveal(){Show();WindowState=FormWindowState.Normal;Activate();LoadData(false);}
    Cronos(){
        Text="Cronos";Font=new Font("Segoe UI",10);BackColor=Color.FromArgb(29,31,36);ForeColor=Color.White;
        ClientSize=new Size(448,532);MinimumSize=new Size(464,340);StartPosition=FormStartPosition.CenterScreen;
        list.Dock=DockStyle.Fill;list.AutoScroll=true;list.WrapContents=false;list.FlowDirection=FlowDirection.TopDown;list.Padding=new Padding(12);
        status.Dock=DockStyle.Bottom;status.Height=48;status.Padding=new Padding(14,4,4,0);status.ForeColor=Color.LightGray;
        Controls.Add(list);Controls.Add(status);Icon=Icon.ExtractAssociatedIcon(Application.ExecutablePath);
        tray.Icon=Icon;tray.Text="Cronos";tray.MouseClick+=(s,e)=>{if(e.Button==MouseButtons.Left)Reveal();};
        tray.ContextMenuStrip=new ContextMenuStrip();tray.ContextMenuStrip.Items.Add("Open Cronos",null,(s,e)=>Reveal());
        tray.ContextMenuStrip.Items.Add("Quit",null,(s,e)=>{quitting=true;Close();});
        FormClosing+=(s,e)=>{if(!quitting && e.CloseReason==CloseReason.UserClosing){e.Cancel=true;Hide();}else tray.Dispose();};
        timer.Interval=15000;timer.Tick+=(s,e)=>{if(Visible)LoadData(false);};
    }
    [STAThread]static int Main(string[] args){
        Application.EnableVisualStyles();Application.SetCompatibleTextRenderingDefault(false);
        using(var app=new Cronos()){
            if(args.Length==1 && args[0]=="--smoke"){
                try {
                var snapshot=new JavaScriptSerializer().Deserialize<Obj>(Call("data"));
                if(Get(snapshot,"project")!="" && Environment.GetEnvironmentVariable("CRONOS_FIXTURE_PREVIEW")!="yes")app.tab="Cloud";
                app.DrawData(snapshot);
                if(app.tab=="Cloud" && app.list.Controls.Count<4)return 4;
                app.Show();Application.DoEvents();
                if(Environment.GetEnvironmentVariable("CRONOS_FIXTURE_PREVIEW")=="yes"){
                    if(Items(snapshot,"rows").Length!=5 || app.list.Controls.Count<8 || app.tab!="Accounts")return 3;
                    app.status.Text="Click to copy · right-click for login · ~ last known";
                    using(var bmp=new Bitmap(app.Width,app.Height)){
                        app.DrawToBitmap(bmp,new Rectangle(Point.Empty,app.Size));
                        bmp.Save(Path.Combine(Dir,"windows.png"),System.Drawing.Imaging.ImageFormat.Png);
                    }
                }
                return app.list.Controls.Count>=2?0:1;
                } catch(Exception ex) {
                    File.WriteAllText(Path.Combine(Dir,"smoke-error.txt"),ex.ToString());
                    return 2;
                }
            }
            app.tray.Visible=true;app.Shown+=(s,e)=>app.LoadData(false);app.timer.Start();Application.Run(app);
        }return 0;
    }
}
