// Read-only test verifier, not an execution sandbox or production authorization.
using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using Microsoft.Win32.SafeHandles;

public static class DirectoryScopeProbe {
  const uint READ_ATTRIBUTES=0x80, SHARE_READ=1, OPEN_EXISTING=3,
    BACKUP_SEMANTICS=0x02000000, OPEN_REPARSE_POINT=0x00200000,
    DIRECTORY=0x10, REPARSE_POINT=0x400;
  [StructLayout(LayoutKind.Sequential)] struct Info {
    public uint Attributes; public System.Runtime.InteropServices.ComTypes.FILETIME Creation, Access, Write;
    public uint Volume, SizeHigh, SizeLow, Links, IndexHigh, IndexLow;
  }
  [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)] static extern SafeFileHandle CreateFileW(string path,uint access,uint share,IntPtr attributes,uint creation,uint flags,IntPtr template);
  [DllImport("kernel32.dll", SetLastError=true)] static extern bool GetFileInformationByHandle(SafeFileHandle handle,out Info info);
  [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)] static extern uint GetFinalPathNameByHandleW(SafeFileHandle handle,StringBuilder path,uint length,uint flags);
  [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)] static extern IntPtr LoadLibraryExW(string name,IntPtr unused,uint flags);
  [DllImport("kernel32.dll", CharSet=CharSet.Ansi, SetLastError=true)] static extern IntPtr GetProcAddress(IntPtr module,string name);
  [DllImport("kernel32.dll")] static extern bool FreeLibrary(IntPtr module);
  public static bool HasMxcExport() {
    var mod=LoadLibraryExW("processmodel.dll",IntPtr.Zero,0x800 /* system32 */);
    if (mod==IntPtr.Zero) return false;
    try { return GetProcAddress(mod,"Experimental_CreateProcessInSandbox")!=IntPtr.Zero; }
    finally { FreeLibrary(mod); }
  }
  static Exception Error(string code) {return new InvalidOperationException(code);}
  static bool Exact(string x,string y) {return String.Equals(x,y,StringComparison.OrdinalIgnoreCase);}
  static string Root(string path) {
    if (String.IsNullOrEmpty(path) || path.Length!=3 || !((path[0]>='A'&&path[0]<='Z')||(path[0]>='a'&&path[0]<='z')) || path[1]!=':' || (path[2]!='\\'&&path[2]!='/')) throw Error("invalid_volume_root");
    return Char.ToUpperInvariant(path[0])+":\\";
  }
  static string[] Parts(string relative) {
    if(relative==null||relative.Length>4096) throw Error("invalid_relative");
    if(relative.Length==0)return new string[0];
    var parts=relative.Replace('/','\\').Split('\\');
    foreach(var p in parts) {
      if(p.Length==0||p=="."||p==".."||p.EndsWith(" ")||p.EndsWith(".")||p.IndexOfAny(Path.GetInvalidFileNameChars())>=0||System.Text.RegularExpressions.Regex.IsMatch(p,@"^(CON|PRN|AUX|NUL|COM[1-9¹²³]|LPT[1-9¹²³])(?:\.|$)",System.Text.RegularExpressions.RegexOptions.IgnoreCase|System.Text.RegularExpressions.RegexOptions.CultureInvariant))throw Error("invalid_relative");
    }
    return parts;
  }
  static Info Open(string path,List<SafeFileHandle> handles) {
    // No write/delete sharing; failure (including a busy directory) fails closed.
    var h=CreateFileW(path,READ_ATTRIBUTES,SHARE_READ,IntPtr.Zero,OPEN_EXISTING,BACKUP_SEMANTICS|OPEN_REPARSE_POINT,IntPtr.Zero);
    if(h.IsInvalid) {int err=Marshal.GetLastWin32Error();h.Dispose();throw new Win32Exception(err,"directory_open_failed");}
    handles.Add(h);Info i;
    if(!GetFileInformationByHandle(h,out i))throw new Win32Exception(Marshal.GetLastWin32Error(),"identity_failed");
    if((i.Attributes&DIRECTORY)==0||(i.Attributes&REPARSE_POINT)!=0)throw Error("reparse_or_not_directory");
    StringBuilder actual=new StringBuilder(32768);
    uint n=GetFinalPathNameByHandleW(h,actual,(uint)actual.Capacity,0);
    if(n==0||n>=actual.Capacity)throw Error("final_path_unavailable");
    string final=actual.ToString();
    if(!final.StartsWith(@"\\?\",StringComparison.Ordinal)||!Exact(final.Substring(4),path))throw Error("noncanonical_alias");
    return i;
  }
  static string Id(Info i) {return i.Volume.ToString()+":"+(((ulong)i.IndexHigh<<32)|i.IndexLow).ToString();}
  public static string Inspect(string root,string relative,string expectedRootId) {
    root=Root(root);var parts=Parts(relative);var handles=new List<SafeFileHandle>();
    try {
      Info rootInfo=Open(root,handles);var rootId=Id(rootInfo);
      if(parts.Length>0&&String.IsNullOrEmpty(expectedRootId))throw Error("missing_trusted_root_identity");
      if(!String.IsNullOrEmpty(expectedRootId)&&!String.Equals(expectedRootId,rootId,StringComparison.Ordinal))throw Error("root_identity_changed");
      Info last=rootInfo;string cwd=root;
      foreach(var part in parts){cwd=Path.Combine(cwd,part);last=Open(cwd,handles);if(last.Volume!=rootInfo.Volume)throw Error("cross_volume_denied");}
      return rootId+"|"+Id(last)+"|"+cwd;
    } finally {for(int i=handles.Count-1;i>=0;i--)handles[i].Dispose();}
  }
}
