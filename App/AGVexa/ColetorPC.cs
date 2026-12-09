using System;
using System.Collections.Generic;
using System.Linq;
using System.Management;

namespace AGVexa
{
    // Lê a configuração do computador pelo WMI (o mesmo que o Diagnostico-PC.ps1 usa)
    public static class ColetorPC
    {
        public static InfoPC Coletar()
        {
            var pc = new InfoPC { Computador = Environment.MachineName, Discos = new List<string>() };

            foreach (var o in Consultar("SELECT Manufacturer, Model FROM Win32_ComputerSystem"))
                pc.Modelo = Juntar(Texto(o, "Manufacturer"), Texto(o, "Model"));

            foreach (var o in Consultar("SELECT Caption, BuildNumber FROM Win32_OperatingSystem"))
                pc.Windows = Texto(o, "Caption").Replace("Microsoft ", "") + " (build " + Texto(o, "BuildNumber") + ")";

            pc.Processador = string.Join(" + ", Consultar("SELECT Name FROM Win32_Processor").Select(o => Texto(o, "Name")));

            foreach (var o in Consultar("SELECT Manufacturer, Product FROM Win32_BaseBoard"))
                pc.PlacaMae = Juntar(Texto(o, "Manufacturer"), Texto(o, "Product"));

            // Memória: total, quantidade de pentes e velocidade
            var pentes = Consultar("SELECT Capacity, ConfiguredClockSpeed FROM Win32_PhysicalMemory");
            if (pentes.Count > 0)
            {
                ulong total = 0;
                ulong velocidade = ulong.MaxValue;
                foreach (var o in pentes)
                {
                    total += Numero(o, "Capacity");
                    ulong v = Numero(o, "ConfiguredClockSpeed");
                    if (v > 0 && v < velocidade) velocidade = v;
                }
                string texto = Math.Round(total / 1073741824.0) + " GB (" + pentes.Count + (pentes.Count == 1 ? " pente" : " pentes");
                if (velocidade != ulong.MaxValue) texto += ", " + velocidade + " MHz";
                pc.Memoria = texto + ")";
            }

            // Só placas físicas (ignora adaptadores virtuais de acesso remoto)
            pc.PlacaVideo = string.Join(" + ", Consultar("SELECT Name, PNPDeviceID FROM Win32_VideoController")
                .Where(o => Texto(o, "PNPDeviceID").StartsWith("PCI", StringComparison.OrdinalIgnoreCase))
                .Select(o => Texto(o, "Name")));

            foreach (var o in Consultar("SELECT FriendlyName, MediaType, BusType, Size, SpindleSpeed FROM MSFT_PhysicalDisk", @"root\Microsoft\Windows\Storage"))
            {
                ulong midia = Numero(o, "MediaType");
                ulong barramento = Numero(o, "BusType");
                ulong rotacao = Numero(o, "SpindleSpeed");
                string tipo;
                if (midia == 3) tipo = "HD mecânico";
                else if (midia == 4) tipo = "SSD";
                else if (rotacao > 0 && rotacao < uint.MaxValue) tipo = "HD mecânico";
                else if (barramento == 17) tipo = "SSD";
                else tipo = "tipo não identificado";
                if (barramento == 17) tipo += " NVMe";
                else if (barramento == 7) tipo += " USB";
                double gb = Numero(o, "Size") / 1000000000.0;
                pc.Discos.Add(Texto(o, "FriendlyName") + " (" + Math.Round(gb) + " GB, " + tipo + ")");
            }

            return pc;
        }

        static string Juntar(string fabricante, string modelo)
        {
            if (string.IsNullOrEmpty(fabricante)) return modelo;
            if (string.IsNullOrEmpty(modelo) || modelo.StartsWith(fabricante, StringComparison.OrdinalIgnoreCase)) return modelo ?? fabricante;
            return fabricante + " " + modelo;
        }

        static List<ManagementBaseObject> Consultar(string wql, string escopo = @"root\cimv2")
        {
            var lista = new List<ManagementBaseObject>();
            try
            {
                using (var busca = new ManagementObjectSearcher(escopo, wql))
                {
                    foreach (ManagementBaseObject o in busca.Get()) lista.Add(o);
                }
            }
            catch
            {
                // Classe indisponível nesta versão do Windows: segue sem esse dado
            }
            return lista;
        }

        static string Texto(ManagementBaseObject o, string propriedade)
        {
            try
            {
                object v = o[propriedade];
                return v == null ? "" : v.ToString().Trim();
            }
            catch
            {
                return "";
            }
        }

        static ulong Numero(ManagementBaseObject o, string propriedade)
        {
            try
            {
                object v = o[propriedade];
                return v == null ? 0 : Convert.ToUInt64(v);
            }
            catch
            {
                return 0;
            }
        }
    }
}
