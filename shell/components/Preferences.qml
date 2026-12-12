pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import "../config"

Item {
    id: prefs
    required property var panel
    property var caps: ({})
    property var keys: []
    property var net: ({})
    readonly property var schemas: caps.schemas || {}
    readonly property var networks: (caps.apps || []).filter(a=>a.kind.startsWith("802"))
    property string uuid: ""
    readonly property var current: networks.find(a=>a.uuid===uuid) || networks[0]
    readonly property string selected: current?.uuid || ""
    onSelectedChanged: refreshNetwork()
    function refreshNetwork() {
        if (!selected || network.running) return
        network.command = [Config.cliPath,"preferences","network",selected]
        network.running = true
    }
    function refresh() {
        probe.running = true
        shortcuts.running = true
        refreshNetwork()
    }
    Process {
        id: probe
        command: [Config.cliPath,"preferences","inspect"]
        stdout: StdioCollector {
            onStreamFinished: {
                try { prefs.caps = JSON.parse(text) }
                catch (_) { prefs.panel.report("Couldn’t read device settings") }
            }
        }
    }
    Process {
        id: shortcuts
        command: [Config.cliPath,"preferences","bindings"]
        stdout: StdioCollector {
            onStreamFinished: {
                try { prefs.keys = JSON.parse(text) }
                catch (_) { prefs.panel.report("Couldn’t read shortcuts") }
            }
        }
    }
    Process {
        id: network
        stdout: StdioCollector {
            onStreamFinished: {
                try { prefs.net = JSON.parse(text) }
                catch (_) { prefs.net = {} }
            }
        }
        onExited: if (command[3] !== prefs.selected) Qt.callLater(prefs.refreshNetwork)
    }
    Process {
        id: writer
        stderr: StdioCollector { id: errors }
        onExited: code => {
            prefs.panel.report(code ? errors.text.trim() || "Couldn’t save" : "Saved")
            prefs.refresh()
        }
    }
    function run(...args) {
        if (writer.running) return panel.report("A change is still pending")
        writer.command = [Config.cliPath,"preferences"].concat(args.map(v=>String(v)))
        writer.running = true
    }
    function system(k,v) { run("system",k,v) }
    function edit(label,value,apply,hint,placeholder) { return {kind:"edit",label,value,apply,hint,placeholder} }
    function get(key,fallback) { const [s,k]=key.split("."); return Config.nested(s,k,fallback) }
    function toggle(label,key,fallback=false) {
        return panel.toggleRow(label,get(key,fallback),v=>panel.set(key,v))
    }
    function pick(label,key,options,fallback,hint) {
        return panel.choice(label,options,get(key,fallback),v=>panel.set(key,v),hint)
    }
    function minutes(label,key,options,fallback=0) {
        const fmt = n=>n ? n+" min" : "Off"
        return panel.choice(label,options.map(fmt),fmt(get(key,fallback)),v=>panel.set(key,parseInt(v)||0))
    }
    function schema(label,key,invert=false) {
        return key in schemas ? [panel.toggleRow(label,(schemas[key]==="true")!==invert,v=>system(key,v!==invert))] : []
    }
    function member(label,key,item,invert=false) {
        const list = get(key,[])
        return panel.toggleRow(label,list.includes(item)!==invert,v=>
            panel.set(key,JSON.stringify(v!==invert ? list.concat([item]) : list.filter(x=>x!==item))))
    }
    function connections() {
        const rows=[]
        const id=selected
        const change=(k,v)=>run("modify",id,k,v)
        if (current) {
            const names=networks.map(a=>a.name+(a.device ? " · "+a.device : ""))
            rows.push(panel.section("Saved connections"),panel.choice("Connection",names,names[networks.indexOf(current)],v=>uuid=networks[names.indexOf(v)].uuid))
            if (net.uuid===id) {
                rows.push(panel.toggleRow("Connect automatically",net.auto==="yes",v=>change("auto",v?"yes":"no")),
                    panel.choice("Metered",["Automatic","Yes","No"],({yes:"Yes",no:"No"})[net.metered]||"Automatic",
                        v=>change("metered",v==="Automatic"?"unknown":v.toLowerCase())))
                if (current.kind==="802-11-wireless")
                    rows.push(panel.choice("Hardware address",["Permanent","Stable","Random"],net.private ? net.private[0].toUpperCase()+net.private.slice(1) : "Default",v=>change("private",v.toLowerCase())))
                if (["auto","manual"].includes(net.method)) {
                    rows.push(edit("IPv4",net.method==="auto"?"":[net.address,net.gateway].filter(Boolean).join(", "),v=>change("ip",v),
                        "Address/prefix, gateway · Clear for DHCP","Automatic"),
                        edit("DNS servers",net.dns,v=>change("dns",v),"Comma-separated IPv4 addresses","Automatic"))
                }
                if (current.device) rows.push(panel.link("Apply saved changes","Reapply",()=>change("apply","now")))
            }
        }
        const vpn=(caps.apps||[]).filter(a=>["vpn","wireguard"].includes(a.kind))
        if (vpn.length) rows.push(panel.section("VPN"),...vpn.map(a=>panel.toggleRow(a.name,!!a.device,v=>run("modify",a.uuid,"vpn",v?"up":"down"))))
        if ("proxy" in schemas) {
            rows.push(panel.section("Desktop proxy"),panel.choice("Mode",["None","Manual","Auto"],
                schemas.proxy[0].toUpperCase()+schemas.proxy.slice(1),v=>system("proxy",v.toLowerCase())))
            if (schemas.proxy==="manual") rows.push(edit("HTTP host",schemas.proxyHost,v=>system("proxyHost",v)),
                edit("Port",schemas.proxyPort,v=>system("proxyPort",v)))
            if (schemas.proxy==="auto") rows.push(edit("Configuration URL",schemas.proxyUrl,v=>system("proxyUrl",v)))
        }
        return rows
    }
    function power(profiles) {
        const rows=[]
        if (caps.profiles) {
            const options=["Keep current"].concat(Object.keys(profiles))
            if (panel.sys.liveBattery) rows.push(pick("On battery","power.onBattery",options,options[0]),
                pick("Plugged in","power.pluggedIn",options,options[0]),toggle("Automatic power saver","power.autoSaver"))
        }
        if (panel.sys.liveBattery) {
            rows.push(toggle("Low battery warning","power.warning"))
            if (get("power.warning",false)||get("power.autoSaver",false))
                rows.push(panel.choice("Low battery",["10%","15%","20%","25%"],get("power.threshold",20)+"%",v=>panel.set("power.threshold",parseInt(v))))
        }
        for (const [name,b] of Object.entries(caps.thresholds||{}))
            rows.push(panel.choice("Charge limit · "+name,[80,90,100].filter(v=>v>=b.minimum).map(v=>v+"%"),
                b.limit+"%",v=>run("limit",name,parseInt(v)),"Requires approval · May reset on restart"))
        return rows
    }
    function idle() {
        const rows=[panel.section("Screen and sleep")]
        if (caps.swayidle) {
            rows.push(minutes("Automatic lock","power.lock",[1,2,5,10,15,30,60],5))
            if (caps.brightnessctl && panel.quick.brightness>=0) rows.push(minutes("Dim screen","power.dim",[0,1,2,5,10,15]))
            if (caps.suspend) rows.push(minutes("Suspend","power.suspend",[0,5,10,15,30,60,120]))
        }
        if (caps.lid) rows.push(pick("Close lid","power.lid",["System","Lock","Ignore"].concat(caps.suspend?["Suspend"]:[]),"System"))
        return rows
    }
    function startup() {
        if (!caps.gio) return []
        const apps=DesktopEntries.applications.values.filter(a=>Config.appVisible(a) && a.id).sort((a,b)=>a.name.localeCompare(b.name))
        return [panel.section("At sign-in"),toggle("Reopen apps from the last session","startup.restore"),
            ...apps.map(a=>member(a.name,"startup.enabled",a.id.replace(/\.desktop$/,"")))]
    }
    function privacy() {
        const rows=[]
        if (caps.cliphist) rows.push(toggle("Remember new copies","clipboard.remember",true),
            pick("History limit","clipboard.limit",["50","100","250","500","750","1000"],750),
            toggle("Clear history at sign-out","clipboard.clearOnLogout"))
        const access=[...(caps.camera?schema("Camera","camera",true):[]),...(panel.mic?schema("Microphone","microphone",true):[]),...schema("Location","location")]
        if (access.length) rows.push(panel.section("Permissions · For apps that follow desktop preferences"),...access)
        return rows
    }
    function region() {
        const rows=[panel.section("Region"),panel.fact("System locale",Qt.locale().name)]
        if (caps.localectl && caps.locales?.length>1)
            for (const [key,label,value] of [["LANG","Language",caps.language],["LC_TIME","Regional dates",caps.region]])
                rows.push(panel.choice(label,caps.locales,value,v=>system(key,v),"Takes effect at next sign-in"))
        if (caps.timezone) rows.push(edit("Time zone",caps.timezone,v=>system("timezone",v),"Area/City"))
        if (caps.ntp) rows.push(panel.toggleRow("Automatic time",caps.ntp==="yes",v=>system("ntp",v)))
        return rows.concat([pick("Date format","region.date",["Long","Day first","Month first","ISO"],"Long"),
            pick("Week starts","region.week",["Monday","Sunday"],"Monday"),
            pick("Temperature","region.unit",["°C","°F"],"°C")])
    }
    function maintenance() {
        const rows=[]
        if (caps.checkupdates) rows.push(pick("Check for updates","maintenance.updates",["Off","Daily","Weekly"],"Off"),
            toggle("Notify when available","maintenance.notify",true))
        for (const name of caps.snapshots||[])
            rows.push(pick(name==="home"?"Extra home snapshots":"Extra system snapshots","maintenance."+name,["Off","Hourly","Daily","Weekly"],"Off"))
        if ((caps.snapshots||[]).some(c=>get("maintenance."+c,"Off")!=="Off")) rows.push(pick("Snapshots to keep","maintenance.keep",["5","10","20","50"],10,"Only scheduled Veyra snapshots"))
        return rows
    }
}
