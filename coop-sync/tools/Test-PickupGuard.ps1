$ErrorActionPreference='Stop'
if ([IntPtr]::Size -ne 4) {
    & "$env:WINDIR\SysWOW64\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File $PSCommandPath
    exit $LASTEXITCODE
}
$kit=Split-Path $PSScriptRoot -Parent
$lua=Join-Path $kit 'mod\lua51.dll'
$entry=([IO.File]::ReadAllText("$kit\manifest\managed.json") | ConvertFrom-Json).files | Where-Object path -eq 'lua51.dll'
if ((Get-FileHash -LiteralPath $lua).Hash -ne $entry.sha256) { throw 'Unexpected Lua runtime' }
Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public static class PickupTest {
    const string Lua=@"$lua";
    [DllImport(Lua,CallingConvention=CallingConvention.Cdecl)] public static extern IntPtr luaL_newstate();
    [DllImport(Lua,CallingConvention=CallingConvention.Cdecl)] public static extern void luaL_openlibs(IntPtr L);
    [DllImport(Lua,CallingConvention=CallingConvention.Cdecl)] public static extern int luaL_loadfile(IntPtr L,string path);
    [DllImport(Lua,CallingConvention=CallingConvention.Cdecl)] public static extern int lua_pcall(IntPtr L,int args,int results,int handler);
    [DllImport(Lua,CallingConvention=CallingConvention.Cdecl)] public static extern IntPtr lua_tolstring(IntPtr L,int index,IntPtr len);
    [DllImport(Lua,CallingConvention=CallingConvention.Cdecl)] public static extern void lua_close(IntPtr L);
}
"@
$old=[Environment]::CurrentDirectory
$L=[PickupTest]::luaL_newstate()
try {
    [Environment]::CurrentDirectory=Split-Path $kit -Parent
    [PickupTest]::luaL_openlibs($L)
    if ([PickupTest]::luaL_loadfile($L,'coop-sync/tools/Test-PickupGuard.lua') -or [PickupTest]::lua_pcall($L,0,0,0)) {
        throw [Runtime.InteropServices.Marshal]::PtrToStringAnsi([PickupTest]::lua_tolstring($L,-1,[IntPtr]::Zero))
    }
    'PASS pickup guard: LuaJIT x86, layout, slot 592, bounds, inactive and valid objects, repeat'
} finally {
    [PickupTest]::lua_close($L)
    [Environment]::CurrentDirectory=$old
}
