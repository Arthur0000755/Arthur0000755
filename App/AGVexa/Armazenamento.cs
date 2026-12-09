using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Runtime.Serialization.Json;
using System.Text;

namespace AGVexa
{
    // Cada atendimento fica numa pasta própria: Atendimentos\2026-12-08_1430_Joao-Silva\
    //   atendimento.json  -> dados do cliente, PC e serviços
    //   relatorio.html    -> relatório para o cliente
    //   Diagnostico-*.html, limpeza-*.txt -> gerados pelos scripts
    public static class Armazenamento
    {
        const string SemNome = "Sem-nome";
        static string pastaBase;

        // Ao lado do AGVexa.exe (no pendrive). Se não der para gravar lá, em Documentos\AG Vexa.
        public static string PastaBase
        {
            get
            {
                if (pastaBase == null) pastaBase = EscolherPastaBase();
                return pastaBase;
            }
        }

        static string EscolherPastaBase()
        {
            string[] opcoes =
            {
                Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "Atendimentos"),
                Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.MyDocuments), "AG Vexa", "Atendimentos")
            };
            foreach (var pasta in opcoes)
            {
                try
                {
                    Directory.CreateDirectory(pasta);
                    string teste = Path.Combine(pasta, ".teste-gravacao");
                    File.WriteAllText(teste, "ok");
                    File.Delete(teste);
                    return pasta;
                }
                catch
                {
                }
            }
            return opcoes[1];
        }

        public static string PastaDo(Atendimento a)
        {
            string nomeCliente = NomeParaPasta(a.Cliente);
            if (string.IsNullOrEmpty(a.NomePasta))
            {
                a.NomePasta = a.Data.ToString("yyyy-MM-dd_HHmm") + "_" + nomeCliente;
            }
            else if (a.NomePasta.EndsWith("_" + SemNome) && nomeCliente != SemNome)
            {
                // Começou sem nome e o cliente foi preenchido depois: renomeia a pasta
                string novo = a.NomePasta.Substring(0, a.NomePasta.Length - SemNome.Length) + nomeCliente;
                string antiga = Path.Combine(PastaBase, a.NomePasta);
                string nova = Path.Combine(PastaBase, novo);
                try
                {
                    if (Directory.Exists(antiga) && !Directory.Exists(nova)) Directory.Move(antiga, nova);
                    a.NomePasta = novo;
                }
                catch
                {
                    // Algum script ainda está gravando na pasta: mantém o nome antigo
                }
            }
            string caminho = Path.Combine(PastaBase, a.NomePasta);
            Directory.CreateDirectory(caminho);
            return caminho;
        }

        static string NomeParaPasta(string cliente)
        {
            if (string.IsNullOrWhiteSpace(cliente)) return SemNome;
            var invalidos = Path.GetInvalidFileNameChars();
            var sb = new StringBuilder();
            foreach (char c in cliente.Trim())
            {
                if (char.IsWhiteSpace(c)) sb.Append('-');
                else if (Array.IndexOf(invalidos, c) < 0) sb.Append(c);
            }
            string nome = sb.ToString().Trim('-', '.');
            if (nome.Length > 40) nome = nome.Substring(0, 40);
            return nome.Length == 0 ? SemNome : nome;
        }

        public static void Salvar(Atendimento a)
        {
            string arquivo = Path.Combine(PastaDo(a), "atendimento.json");
            string temporario = arquivo + ".tmp";
            using (var fs = File.Create(temporario))
            {
                new DataContractJsonSerializer(typeof(Atendimento)).WriteObject(fs, a);
            }
            if (File.Exists(arquivo)) File.Delete(arquivo);
            File.Move(temporario, arquivo);
        }

        public static Atendimento Carregar(string pasta)
        {
            string arquivo = Path.Combine(pasta, "atendimento.json");
            var a = LerJson<Atendimento>(File.ReadAllText(arquivo, Encoding.UTF8));
            a.Garantir();
            a.NomePasta = Path.GetFileName(pasta);
            return a;
        }

        public static List<Atendimento> Listar()
        {
            var lista = new List<Atendimento>();
            try
            {
                foreach (var pasta in Directory.GetDirectories(PastaBase))
                {
                    if (!File.Exists(Path.Combine(pasta, "atendimento.json"))) continue;
                    try { lista.Add(Carregar(pasta)); }
                    catch { /* arquivo corrompido: ignora */ }
                }
            }
            catch
            {
            }
            return lista.OrderByDescending(a => a.Data).ToList();
        }

        public static T LerJson<T>(string texto)
        {
            // File.ReadAllText já remove o BOM; o leitor de JSON recebe UTF-8 puro
            using (var ms = new MemoryStream(new UTF8Encoding(false).GetBytes(texto)))
            {
                return (T)new DataContractJsonSerializer(typeof(T)).ReadObject(ms);
            }
        }
    }
}
