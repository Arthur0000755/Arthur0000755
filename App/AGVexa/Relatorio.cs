using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Net;
using System.Text;

namespace AGVexa
{
    // Gera o relatorio.html do atendimento, com a marca da AG Vexa.
    // No navegador: Ctrl+P > "Salvar como PDF" para mandar ao cliente.
    public static class Relatorio
    {
        public static string Gerar(Atendimento a, string pasta)
        {
            var h = new StringBuilder();
            h.Append("<!DOCTYPE html><html lang=\"pt-BR\"><head><meta charset=\"utf-8\">");
            h.Append("<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">");
            h.Append("<title>Relatório - ").Append(T(a.ClienteTexto)).Append(" - ").Append(Marca.Nome).Append("</title>");
            h.Append("<style>").Append(Estilo).Append("</style></head><body><div class=\"pagina\">");

            // Cabeçalho
            h.Append("<header><div><div class=\"marca\"><span>AG</span> Vexa</div>");
            h.Append("<div class=\"slogan\">").Append(T(Marca.Slogan)).Append("</div></div>");
            h.Append("<div class=\"titulo\">Relatório de atendimento<br><small>").Append(a.Data.ToString("dd/MM/yyyy")).Append("</small></div></header>");

            // Cliente
            h.Append("<section class=\"cliente\">");
            Campo(h, "Cliente", a.ClienteTexto);
            Campo(h, "Telefone", a.Telefone);
            Campo(h, "Equipamento", a.Equipamento);
            Campo(h, "Data", a.Data.ToString("dd/MM/yyyy HH:mm"));
            h.Append("</section>");

            if (!string.IsNullOrWhiteSpace(a.Problema))
            {
                h.Append("<h2>Problema relatado</h2><p>").Append(T(a.Problema)).Append("</p>");
            }

            // Configuração do PC
            if (a.Pc != null)
            {
                h.Append("<h2>Configuração do computador</h2><table class=\"config\">");
                foreach (var item in a.Pc.Itens())
                {
                    if (string.IsNullOrWhiteSpace(item.Value)) continue;
                    h.Append("<tr><th>").Append(T(item.Key)).Append("</th><td>").Append(T(item.Value)).Append("</td></tr>");
                }
                h.Append("</table>");
            }

            // Serviços
            h.Append("<h2>Serviços realizados</h2>");
            if (a.Acoes.Count == 0)
            {
                h.Append("<p class=\"vazio\">Nenhum serviço registrado pelo programa.</p>");
            }
            else
            {
                h.Append("<table><tr><th>Serviço</th><th>Início</th><th>Fim</th><th>Situação</th></tr>");
                foreach (var acao in a.Acoes)
                {
                    h.Append("<tr><td>").Append(T(acao.Ferramenta)).Append("</td><td>").Append(T(acao.Inicio))
                     .Append("</td><td>").Append(T(acao.Fim)).Append("</td><td>").Append(T(acao.Situacao)).Append("</td></tr>");
                }
                h.Append("</table>");
            }

            AdicionarFps(h);

            // Recomendações
            if (a.Recomendacoes.Count > 0)
            {
                h.Append("<h2>Recomendações</h2><ul class=\"recomendacoes\">");
                foreach (var r in a.Recomendacoes) h.Append("<li>").Append(T(r)).Append("</li>");
                h.Append("</ul>");
            }

            if (!string.IsNullOrWhiteSpace(a.Observacoes))
            {
                h.Append("<h2>Observações do técnico</h2><p>").Append(T(a.Observacoes)).Append("</p>");
            }

            // Relatório técnico do Diagnostico-PC.ps1, se foi gerado neste atendimento
            var diagnostico = Directory.GetFiles(pasta, "Diagnostico-*.html").OrderByDescending(f => File.GetLastWriteTime(f)).FirstOrDefault();
            if (diagnostico != null)
            {
                h.Append("<p class=\"anexo\">Relatório técnico completo do diagnóstico: <a href=\"")
                 .Append(Uri.EscapeDataString(Path.GetFileName(diagnostico))).Append("\">")
                 .Append(T(Path.GetFileName(diagnostico))).Append("</a></p>");
            }

            // Rodapé com contatos
            h.Append("<footer><strong>").Append(T(Marca.Nome)).Append("</strong> · ").Append(T(Marca.Slogan));
            h.Append("<br>WhatsApp <a href=\"https://wa.me/").Append(Marca.WhatsApp).Append("\">").Append(T(Marca.Telefone)).Append("</a>");
            h.Append(" · Instagram <a href=\"https://instagram.com/").Append(Marca.Instagram).Append("\">@").Append(T(Marca.Instagram)).Append("</a></footer>");
            h.Append("</div></body></html>");

            string arquivo = Path.Combine(pasta, "relatorio.html");
            File.WriteAllText(arquivo, h.ToString(), new UTF8Encoding(true));
            return arquivo;
        }

        // Medições de FPS feitas neste PC pelo Otimizar-Jogos.ps1 (antes x depois)
        static void AdicionarFps(StringBuilder h)
        {
            string arquivo = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.CommonApplicationData),
                "OtimizadorWindows", "fps-historico.json");
            if (!File.Exists(arquivo)) return;
            List<MedicaoFps> medicoes;
            try
            {
                medicoes = Armazenamento.LerJson<List<MedicaoFps>>(File.ReadAllText(arquivo, Encoding.UTF8));
            }
            catch
            {
                return;
            }
            if (medicoes == null || medicoes.Count == 0) return;

            h.Append("<h2>Desempenho em jogos (FPS)</h2>");
            h.Append("<p class=\"nota\">FPS médio = quadros por segundo. 1% low = média dos momentos mais lentos: quanto mais perto do médio, menos travadas.</p>");
            foreach (var grupo in medicoes.Where(m => m != null && !string.IsNullOrEmpty(m.Jogo)).GroupBy(m => m.Jogo))
            {
                var lista = grupo.ToList();
                var base0 = lista[0];
                h.Append("<h3>").Append(T(grupo.Key)).Append("</h3>");
                h.Append("<table><tr><th>Medição</th><th>Data</th><th>FPS médio</th><th>1% low</th><th>Diferença</th></tr>");
                foreach (var m in lista)
                {
                    string diferenca = "";
                    if (m != base0 && base0.FpsMedio > 0)
                    {
                        double dMedia = (m.FpsMedio - base0.FpsMedio) / base0.FpsMedio * 100;
                        diferenca = Pct(dMedia) + " médio";
                        if (base0.Low1 > 0) diferenca += ", " + Pct((m.Low1 - base0.Low1) / base0.Low1 * 100) + " 1% low";
                    }
                    string classe = diferenca.StartsWith("+") ? " class=\"ganho\"" : "";
                    h.Append("<tr><td>").Append(T(m.Rotulo)).Append("</td><td>").Append(T(m.Data))
                     .Append("</td><td>").Append(m.FpsMedio.ToString("0.0")).Append("</td><td>").Append(m.Low1.ToString("0.0"))
                     .Append("</td><td").Append(classe).Append(">").Append(T(diferenca)).Append("</td></tr>");
                }
                h.Append("</table>");
            }
        }

        static string Pct(double valor)
        {
            return (valor >= 0 ? "+" : "") + valor.ToString("0.0") + "%";
        }

        static void Campo(StringBuilder h, string nome, string valor)
        {
            if (string.IsNullOrWhiteSpace(valor)) return;
            h.Append("<div><span>").Append(T(nome)).Append("</span><strong>").Append(T(valor)).Append("</strong></div>");
        }

        // Texto seguro para HTML, mantendo as quebras de linha
        static string T(string texto)
        {
            return WebUtility.HtmlEncode(texto ?? "").Replace("\r\n", "\n").Replace("\n", "<br>");
        }

        const string Estilo = @"
* { box-sizing: border-box; }
body { margin: 0; background: #eceaf5; font-family: 'Segoe UI', Arial, sans-serif; color: #1e1b3a; font-size: 14px; }
.pagina { max-width: 860px; margin: 24px auto; background: #fff; border-radius: 10px; overflow: hidden; box-shadow: 0 2px 12px rgba(30,27,58,.12); }
header { background: #1e1b3a; color: #fff; padding: 22px 28px; display: flex; justify-content: space-between; align-items: center; gap: 16px; flex-wrap: wrap; }
.marca { font-size: 30px; font-weight: 700; letter-spacing: .5px; }
.marca span { color: #a78bfa; }
.slogan { color: #c4b5fd; font-size: 14px; }
.titulo { text-align: right; font-size: 16px; font-weight: 600; }
.titulo small { font-weight: 400; color: #c4b5fd; }
.cliente { display: grid; grid-template-columns: repeat(auto-fit, minmax(180px, 1fr)); gap: 12px; padding: 18px 28px; background: #f6f4ff; border-bottom: 1px solid #e3e1ef; }
.cliente span { display: block; font-size: 12px; color: #6b6890; }
h2 { font-size: 17px; margin: 26px 28px 10px; color: #6d28d9; border-bottom: 2px solid #ede9fe; padding-bottom: 6px; }
h3 { font-size: 15px; margin: 16px 28px 6px; }
p, ul { margin: 0 28px 10px; line-height: 1.5; }
.nota, .vazio { color: #6b6890; font-size: 13px; }
table { width: calc(100% - 56px); margin: 0 28px 10px; border-collapse: collapse; }
th, td { text-align: left; padding: 7px 10px; border-bottom: 1px solid #ecebf3; vertical-align: top; }
th { background: #f6f4ff; font-weight: 600; font-size: 13px; }
table.config th { width: 200px; }
td.ganho { color: #15803d; font-weight: 600; }
.recomendacoes li { margin-bottom: 4px; }
.anexo { font-size: 13px; color: #6b6890; }
a { color: #6d28d9; }
footer { margin-top: 28px; padding: 18px 28px; background: #1e1b3a; color: #e9e6ff; text-align: center; line-height: 1.7; }
footer a { color: #c4b5fd; }
@media print {
  body { background: #fff; }
  .pagina { box-shadow: none; margin: 0; max-width: none; border-radius: 0; }
  header, footer, .cliente, th { -webkit-print-color-adjust: exact; print-color-adjust: exact; }
}
@media (max-width: 600px) {
  header { padding: 18px; }
  .titulo { text-align: left; }
  h2, h3, p, ul { margin-left: 16px; margin-right: 16px; }
  table { width: calc(100% - 32px); margin-left: 16px; margin-right: 16px; }
  .cliente { padding: 16px; }
}
";
    }
}
