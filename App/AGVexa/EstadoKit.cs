using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Runtime.Serialization;
using System.Text;
using System.Threading.Tasks;

namespace AGVexa
{
    // Estado das otimizações, gerado pelo Estado-Kit.ps1 (só leitura): prévia, backup e diário
    [DataContract]
    public class EstadoKit
    {
        [DataMember] public int Versao { get; set; }
        [DataMember] public string Gerado { get; set; }
        [DataMember] public string Computador { get; set; }
        [DataMember] public int Build { get; set; }
        [DataMember] public List<ScriptEstado> Scripts { get; set; }
        [DataMember] public List<ItemPrevia> Previa { get; set; }
        [DataMember] public List<LinhaDiario> Diario { get; set; }
        [DataMember] public string DiarioErro { get; set; }

        public void Garantir()
        {
            if (Scripts == null) Scripts = new List<ScriptEstado>();
            if (Previa == null) Previa = new List<ItemPrevia>();
            if (Diario == null) Diario = new List<LinhaDiario>();
            foreach (var s in Scripts)
            {
                if (s.Grupos == null) s.Grupos = new List<GrupoBackup>();
                foreach (var g in s.Grupos)
                {
                    g.Script = s.Script;
                    if (g.Itens == null) g.Itens = new List<ItemBackup>();
                }
            }
        }

        // Todos os grupos do backup dos dois otimizadores
        public List<GrupoBackup> Grupos()
        {
            return Scripts.SelectMany(s => s.Grupos).ToList();
        }

        public int ItensAlterar()
        {
            return Previa.Count(p => p.Situacao == "Alterar");
        }

        // Avisos para a tela: backup ilegível ou diário com erro
        public string Avisos()
        {
            var sb = new StringBuilder();
            foreach (var s in Scripts.Where(x => x.Existe && !x.Legivel))
            {
                sb.AppendLine("Backup do " + s.Script + " ilegível (" + s.Erro + "). Nada dele pode ser restaurado por aqui; o script também bloqueia novas alterações até o arquivo ser corrigido.");
            }
            if (!string.IsNullOrEmpty(DiarioErro)) sb.AppendLine("Diário de alterações ilegível: " + DiarioErro);
            return sb.ToString().TrimEnd();
        }
    }

    [DataContract]
    public class ScriptEstado
    {
        [DataMember] public string Script { get; set; }
        [DataMember] public string Arquivo { get; set; }
        [DataMember] public bool Existe { get; set; }
        [DataMember] public bool Legivel { get; set; }
        [DataMember] public string Erro { get; set; }
        [DataMember] public List<GrupoBackup> Grupos { get; set; }
    }

    // Um ajuste (ou item solto) do backup: é a unidade da restauração individual
    [DataContract]
    public class GrupoBackup
    {
        [DataMember] public string Grupo { get; set; }
        [DataMember] public string Categoria { get; set; }
        [DataMember] public string Ajuste { get; set; }
        [DataMember] public string Nivel { get; set; }
        [DataMember] public int Quantidade { get; set; }
        [DataMember] public List<ItemBackup> Itens { get; set; }

        // Otimizador dono do backup (preenchido depois de ler)
        public string Script { get; set; }

        public string ItensTexto()
        {
            var sb = new StringBuilder();
            foreach (var i in Itens) sb.AppendLine("• " + i.Item + "\n   valor original: " + i.Original);
            return sb.ToString().TrimEnd();
        }
    }

    [DataContract]
    public class ItemBackup
    {
        [DataMember] public string Tipo { get; set; }
        [DataMember] public string Item { get; set; }
        [DataMember] public string Original { get; set; }
    }

    [DataContract]
    public class ItemPrevia
    {
        [DataMember] public string Id { get; set; }
        [DataMember] public string Titulo { get; set; }
        [DataMember] public string Nivel { get; set; }
        [DataMember] public string Item { get; set; }
        [DataMember] public string Atual { get; set; }
        [DataMember] public string Novo { get; set; }
        [DataMember] public string Situacao { get; set; }
        [DataMember] public string Observacao { get; set; }
    }

    [DataContract]
    public class LinhaDiario
    {
        [DataMember] public string Data { get; set; }
        [DataMember] public string Script { get; set; }
        [DataMember] public string Acao { get; set; }
        [DataMember] public string Ajuste { get; set; }
        [DataMember] public string Item { get; set; }
        [DataMember] public string Antes { get; set; }
        [DataMember] public string Depois { get; set; }
        [DataMember] public string Erro { get; set; }

        public string DataTexto
        {
            get
            {
                DateTime d;
                return DateTime.TryParse(Data, out d) ? d.ToString("dd/MM/yyyy HH:mm") : Data;
            }
        }
    }

    public static class LeitorEstado
    {
        public const string Script = "Estado-Kit.ps1";
        public const string NomeArquivo = "estado-alteracoes.json";

        // Roda o Estado-Kit.ps1 (janela minimizada, visível na barra de tarefas) e lê o JSON.
        // O arquivo fica na pasta do atendimento como registro do que havia no PC.
        public static Task<EstadoKit> Gerar(string pastaAtendimento)
        {
            if (Ferramentas.PastaScripts == null) throw new InvalidOperationException("Pasta dos scripts não encontrada.");
            string script = Path.Combine(Ferramentas.PastaScripts, Script);
            if (!File.Exists(script)) throw new FileNotFoundException("Script não encontrado: " + script);
            string saida = Path.Combine(pastaAtendimento, NomeArquivo);

            var inicio = new ProcessStartInfo("powershell.exe",
                "-NoProfile -ExecutionPolicy Bypass -File \"" + script + "\" -Saida \"" + saida + "\"")
            {
                UseShellExecute = true,
                WindowStyle = ProcessWindowStyle.Minimized,
                WorkingDirectory = Ferramentas.PastaScripts
            };
            return Task.Run(() =>
            {
                int codigo;
                using (var p = Process.Start(inicio))
                {
                    p.WaitForExit();
                    codigo = p.ExitCode;
                }
                if (codigo != 0 || !File.Exists(saida))
                {
                    throw new InvalidOperationException("O " + Script + " terminou com o código " + codigo + ".");
                }
                var estado = Armazenamento.LerJson<EstadoKit>(File.ReadAllText(saida, Encoding.UTF8));
                estado.Garantir();
                return estado;
            });
        }
    }
}
