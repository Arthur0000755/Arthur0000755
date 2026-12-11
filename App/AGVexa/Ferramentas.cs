using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Threading.Tasks;

namespace AGVexa
{
    public class Ferramenta
    {
        public string Titulo { get; set; }
        public string Descricao { get; set; }
        public string Script { get; set; }
        // "{pasta}" é trocado pela pasta do atendimento
        public string Argumentos { get; set; }
        // Se preenchido, pergunta antes de executar
        public string Confirmacao { get; set; }
        // Mostra a prévia da otimização recomendada (aba Alterações) antes de perguntar
        public bool ExigePrevia { get; set; }
    }

    // Roda os scripts .ps1 do kit (os mesmos já testados), cada um na sua janela
    public static class Ferramentas
    {
        // Código de saída quando a janela do PowerShell é fechada no X
        public const int JanelaFechada = unchecked((int)0xC000013A);

        public static readonly List<Ferramenta> Lista = new List<Ferramenta>
        {
            new Ferramenta
            {
                Titulo = "Diagnóstico do PC",
                Descricao = "Relatório de hardware, saúde dos discos, RAM e o que deixa o PC lento. Fica salvo na pasta do atendimento.",
                Script = "Diagnostico-PC.ps1",
                Argumentos = "-Pasta {pasta}"
            },
            new Ferramenta
            {
                Titulo = "Otimização recomendada",
                Descricao = "Aplica a otimização recomendada do Windows sem perguntas, com ponto de restauração e backup.",
                Script = "Otimizar-Windows.ps1",
                Argumentos = "-Recomendado",
                Confirmacao = "Aplicar a otimização recomendada do Windows?\n\nÉ criado um ponto de restauração antes, e tudo pode ser desfeito.",
                ExigePrevia = true
            },
            new Ferramenta
            {
                Titulo = "Otimizar Windows (escolher)",
                Descricao = "Menu completo do otimizador: escolha item por item, remova bloatware e programas da inicialização.",
                Script = "Otimizar-Windows.ps1"
            },
            new Ferramenta
            {
                Titulo = "Reparo completo",
                Descricao = "DISM + SFC + verificação do disco, sem perguntas. Pode levar de 15 a 60 minutos.",
                Script = "Reparar-Windows.ps1",
                Argumentos = "-Completo",
                Confirmacao = "Iniciar o reparo completo (DISM + SFC + CHKDSK)?\n\nPode levar de 15 a 60 minutos."
            },
            new Ferramenta
            {
                Titulo = "Reparar Windows (escolher)",
                Descricao = "Menu de reparo: Windows Update, rede, DNS e verificação de disco.",
                Script = "Reparar-Windows.ps1"
            },
            new Ferramenta
            {
                Titulo = "Limpeza profunda",
                Descricao = "Temporários, logs antigos, cache do Windows Update e Lixeira. O log fica na pasta do atendimento.",
                Script = "Limpeza-Profunda.ps1",
                Argumentos = "-PastaLog {pasta}"
            },
            new Ferramenta
            {
                Titulo = "Otimização para jogos",
                Descricao = "Verificação do PC gamer, medição de FPS antes/depois, otimizações e modo automático da sessão de jogo.",
                Script = "Otimizar-Jogos.ps1"
            },
            new Ferramenta
            {
                Titulo = "Pós-formatação",
                Descricao = "Instala os programas pelo winget e atualiza todos os já instalados.",
                Script = "Pos-Formatacao.ps1"
            },
            new Ferramenta
            {
                Titulo = "Desfazer otimização do Windows",
                Descricao = "Volta tudo o que a otimização do Windows alterou. Para desfazer um ajuste só, use a aba Alterações.",
                Script = "Otimizar-Windows.ps1",
                Argumentos = "-Restaurar",
                Confirmacao = "Desfazer TODAS as alterações da otimização do Windows?"
            },
            new Ferramenta
            {
                Titulo = "Desfazer otimização para jogos",
                Descricao = "Volta tudo o que a otimização para jogos alterou. Para desfazer um ajuste só, use a aba Alterações.",
                Script = "Otimizar-Jogos.ps1",
                Argumentos = "-Restaurar",
                Confirmacao = "Desfazer TODAS as alterações da otimização para jogos?"
            }
        };

        static string pastaScripts;
        static bool procurou;

        // Procura os .ps1 ao lado do AGVexa.exe, numa subpasta "Scripts" ou nas pastas acima
        public static string PastaScripts
        {
            get
            {
                if (!procurou)
                {
                    pastaScripts = Localizar();
                    procurou = true;
                }
                return pastaScripts;
            }
        }

        static string Localizar()
        {
            var dir = new DirectoryInfo(AppDomain.CurrentDomain.BaseDirectory);
            for (int i = 0; i < 7 && dir != null; i++)
            {
                if (File.Exists(Path.Combine(dir.FullName, "Otimizar-Windows.ps1"))) return dir.FullName;
                string sub = Path.Combine(dir.FullName, "Scripts");
                if (File.Exists(Path.Combine(sub, "Otimizar-Windows.ps1"))) return sub;
                dir = dir.Parent;
            }
            return null;
        }

        public static Task<int> Executar(Ferramenta f, string pastaAtendimento)
        {
            if (PastaScripts == null) throw new InvalidOperationException("Pasta dos scripts não encontrada.");
            string caminho = Path.Combine(PastaScripts, f.Script);
            if (!File.Exists(caminho)) throw new FileNotFoundException("Script não encontrado: " + caminho);

            string argumentos = (f.Argumentos ?? "").Replace("{pasta}", Aspas(pastaAtendimento));
            // O "& script" roda o .ps1; no fim a janela espera o ENTER para o técnico ler o resultado
            // (os modos automáticos dos scripts fecham a janela assim que terminam).
            // O código de saída do script é devolvido (a restauração usa 1 = incompleta).
            string comando = "$global:LASTEXITCODE = 0; & " + Aspas(caminho) + " " + argumentos + "; $codigo = $LASTEXITCODE; " +
                "Write-Host ''; Write-Host 'Concluído. Pressione ENTER para fechar esta janela.' -ForegroundColor Green; " +
                "Read-Host | Out-Null; exit $codigo";

            // Aspas duplas dentro do comando (ex.: nome de um ajuste) vão escapadas na linha de comando
            var inicio = new ProcessStartInfo("powershell.exe",
                "-NoProfile -ExecutionPolicy Bypass -Command \"" + comando.Replace("\"", "\\\"") + "\"")
            {
                UseShellExecute = false,
                CreateNoWindow = false,
                WorkingDirectory = PastaScripts
            };
            var processo = Process.Start(inicio);
            return Task.Run(() =>
            {
                processo.WaitForExit();
                int codigo = processo.ExitCode;
                processo.Dispose();
                return codigo;
            });
        }

        // Texto entre aspas simples do PowerShell (aspas simples internas viram duas)
        public static string Aspas(string texto)
        {
            return "'" + texto.Replace("'", "''") + "'";
        }
    }
}
