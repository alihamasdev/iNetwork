using System.Runtime.InteropServices;
using System.Text;

namespace INetwork.Services;

/// <summary>
/// Persists router admin passwords securely in Windows Credential Manager
/// (native Windows equivalent of macOS Keychain), encrypted per Windows user.
/// </summary>
public static class CredentialStore
{
    private const uint CredTypeGeneric = 1;
    private const uint CredPersistLocalMachine = 2;

    private static string TargetName(string host) => $"iNetwork:router:{(host ?? string.Empty).Trim()}";

    public static void SavePassword(string host, string password)
    {
        if (string.IsNullOrWhiteSpace(host)) return;

        var target = TargetName(host);
        if (string.IsNullOrEmpty(password))
        {
            DeletePassword(host);
            return;
        }

        var secretBytes = Encoding.Unicode.GetBytes(password);
        var blobPtr = Marshal.AllocCoTaskMem(secretBytes.Length);
        try
        {
            Marshal.Copy(secretBytes, 0, blobPtr, secretBytes.Length);
            var credential = new CREDENTIAL
            {
                Type = CredTypeGeneric,
                TargetName = target,
                UserName = host.Trim(),
                CredentialBlob = blobPtr,
                CredentialBlobSize = (uint)secretBytes.Length,
                Persist = CredPersistLocalMachine,
                Comment = "iNetwork Router Admin Password"
            };

            CredWriteW(ref credential, 0);
        }
        finally
        {
            Marshal.FreeCoTaskMem(blobPtr);
        }
    }

    public static string? LoadPassword(string host)
    {
        if (string.IsNullOrWhiteSpace(host)) return null;

        var target = TargetName(host);
        if (!CredReadW(target, CredTypeGeneric, 0, out var credPtr) || credPtr == IntPtr.Zero)
        {
            return null;
        }

        try
        {
            var credential = Marshal.PtrToStructure<CREDENTIAL>(credPtr);
            if (credential.CredentialBlob == IntPtr.Zero || credential.CredentialBlobSize == 0)
            {
                return null;
            }

            var bytes = new byte[credential.CredentialBlobSize];
            Marshal.Copy(credential.CredentialBlob, bytes, 0, bytes.Length);
            return Encoding.Unicode.GetString(bytes);
        }
        finally
        {
            CredFree(credPtr);
        }
    }

    public static void DeletePassword(string host)
    {
        if (string.IsNullOrWhiteSpace(host)) return;
        CredDeleteW(TargetName(host), CredTypeGeneric, 0);
    }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    private struct CREDENTIAL
    {
        public uint Flags;
        public uint Type;
        public string TargetName;
        public string? Comment;
        public System.Runtime.InteropServices.ComTypes.FILETIME LastWritten;
        public uint CredentialBlobSize;
        public IntPtr CredentialBlob;
        public uint Persist;
        public uint AttributeCount;
        public IntPtr Attributes;
        public string? TargetAlias;
        public string? UserName;
    }

    [DllImport("advapi32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    private static extern bool CredWriteW(ref CREDENTIAL userCredential, uint flags);

    [DllImport("advapi32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    private static extern bool CredReadW(string target, uint type, uint reservedFlag, out IntPtr credentialPtr);

    [DllImport("advapi32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    private static extern bool CredDeleteW(string target, uint type, uint flags);

    [DllImport("advapi32.dll", SetLastError = true)]
    private static extern void CredFree(IntPtr buffer);
}
