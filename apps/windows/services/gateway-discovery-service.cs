using System.Net.NetworkInformation;
using System.Net.Sockets;

namespace INetwork.Services;

public static class GatewayDiscoveryService
{
    /// <summary>
    /// Reads the active IPv4 default router gateway from Windows network interfaces.
    /// </summary>
    public static string? DetectDefaultGateway()
    {
        try
        {
            var interfaces = NetworkInterface.GetAllNetworkInterfaces()
                .Where(ni =>
                    ni.OperationalStatus == OperationalStatus.Up &&
                    ni.NetworkInterfaceType != NetworkInterfaceType.Loopback &&
                    ni.NetworkInterfaceType != NetworkInterfaceType.Tunnel)
                .OrderByDescending(ni =>
                    ni.NetworkInterfaceType == NetworkInterfaceType.Wireless80211 ||
                    ni.NetworkInterfaceType == NetworkInterfaceType.Ethernet);

            foreach (var ni in interfaces)
            {
                var ipProps = ni.GetIPProperties();
                var gateway = ipProps.GatewayAddresses
                    .Select(g => g.Address)
                    .FirstOrDefault(addr =>
                        addr.AddressFamily == AddressFamily.InterNetwork &&
                        !addr.ToString().Equals("0.0.0.0", StringComparison.Ordinal));

                if (gateway is not null)
                {
                    return gateway.ToString();
                }
            }
        }
        catch
        {
            return null;
        }

        return null;
    }
}
