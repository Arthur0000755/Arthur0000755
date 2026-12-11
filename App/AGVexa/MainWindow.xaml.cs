using System;
using System.Collections.Generic;
using System.Collections.ObjectModel;
using System.ComponentModel;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;

namespace AGVexa
{
    public partial class MainWindow : Window
    {
        static readonly string[] RecomendacoesPadrao =
        {
            "Trocar o HD mecânico por um SSD",
            "Aumentar a memória RAM",
            "Usar 2 pentes de memória iguais (dual channel)",
            "Ativar o XMP/EXPO da memória na BIOS",
            "Limpeza interna e troca da pasta térmica",
            "Atualizar o driver da placa de vídeo",
            "Fazer backup dos arquivos importantes",
            "Trocar a bateria do notebook",
            "Verificar ou trocar a fonte",
            "Manter o Windows atualizado"
        };

        Atendimento atual;
        readonly ObservableCollection<AcaoRealizada> acoes = new ObservableCollection<AcaoRealizada>();
        List<Atendimento> historico = new List<Atendimento>();
        int ferramentasRodando;

        public MainWindow()
        {
            InitializeComponent();
            listaFerramentas.ItemsSource = Ferramentas.Lista;
            listaAcoes.ItemsSource = acoes;
            foreach (var texto in RecomendacoesPadrao)
            {
                painelRecomendacoes.Children.Add(new CheckBox { Content = texto, Width = 380, Margin = new Thickness(0, 4, 0, 4) });
            }
            Closing += Janela_Closing;

            NovoAtendimento();
            CarregarHistorico();
            txtStatus.Text = "Scripts: " + (Ferramentas.PastaScripts ?? "NÃO ENCONTRADOS (coloque o AGVexa.exe na pasta do kit)") +
                             "     |     Atendimentos: " + Armazenamento.PastaBase;
        }

        // ------------------------------------------------------------------
        // Atendimento atual
        // ------------------------------------------------------------------
        void NovoAtendimento()
        {
            atual = new Atendimento();
            MostrarAtendimento();
            LerPc(atual);
        }

        void MostrarAtendimento()
        {
            txtCliente.Text = atual.Cliente ?? "";
            txtTelefone.Text = atual.Telefone ?? "";
            txtEquipamento.Text = atual.Equipamento ?? "";
            txtProblema.Text = atual.Problema ?? "";
            txtObservacoes.Text = atual.Observacoes ?? "";

            acoes.Clear();
            foreach (var a in atual.Acoes) acoes.Add(a);

            var outras = new List<string>(atual.Recomendacoes);
            foreach (CheckBox cb in painelRecomendacoes.Children)
            {
                string texto = (string)cb.Content;
                cb.IsChecked = atual.Recomendacoes.Contains(texto);
                outras.Remove(texto);
            }
            txtOutraRecomendacao.Text = string.Join("; ", outras);

            txtInfoPc.Text = atual.Pc != null ? atual.Pc.Resumo() : "Lendo as informações deste computador...";
            txtRelatorioInfo.Text = "";
            AtualizarCabecalho();
        }

        // Passa o que está na tela para o atendimento atual
        void LerFormulario()
        {
            atual.Cliente = txtCliente.Text.Trim();
            atual.Telefone = txtTelefone.Text.Trim();
            atual.Equipamento = txtEquipamento.Text.Trim();
            atual.Problema = txtProblema.Text.Trim();
            atual.Observacoes = txtObservacoes.Text.Trim();
            atual.Recomendacoes = new List<string>();
            foreach (CheckBox cb in painelRecomendacoes.Children)
            {
                if (cb.IsChecked == true) atual.Recomendacoes.Add((string)cb.Content);
            }
            foreach (var outra in txtOutraRecomendacao.Text.Split(';'))
            {
                if (outra.Trim().Length > 0) atual.Recomendacoes.Add(outra.Trim());
            }
        }

        bool SalvarAtendimento(Atendimento a, bool avisarErro = true)
        {
            try
            {
                if (a == atual) LerFormulario();
                Armazenamento.Salvar(a);
                return true;
            }
            catch (Exception ex)
            {
                if (avisarErro)
                {
                    MessageBox.Show("Não foi possível salvar o atendimento:\n\n" + ex.Message, Marca.Nome,
                        MessageBoxButton.OK, MessageBoxImage.Warning);
                }
                return false;
            }
        }

        void AtualizarCabecalho()
        {
            string cliente = txtCliente.Text.Trim();
            txtClienteAtual.Text = cliente.Length == 0 ? "Novo atendimento" : "Atendimento: " + cliente;
        }

        async void LerPc(Atendimento alvo)
        {
            if (alvo == atual) txtInfoPc.Text = "Lendo as informações deste computador...";
            InfoPC info;
            try
            {
                info = await Task.Run(() => ColetorPC.Coletar());
            }
            catch (Exception ex)
            {
                if (alvo == atual) txtInfoPc.Text = "Não foi possível ler as informações: " + ex.Message;
                return;
            }
            alvo.Pc = info;
            if (alvo == atual) txtInfoPc.Text = info.Resumo();
            if (alvo.TemDados) SalvarAtendimento(alvo, false);
        }

        void Cliente_TextChanged(object sender, TextChangedEventArgs e)
        {
            AtualizarCabecalho();
        }

        void Salvar_Click(object sender, RoutedEventArgs e)
        {
            if (SalvarAtendimento(atual))
            {
                CarregarHistorico();
                txtStatus.Text = "Atendimento salvo em " + Armazenamento.PastaDo(atual);
            }
        }

        void Novo_Click(object sender, RoutedEventArgs e)
        {
            LerFormulario();
            if (atual.TemDados) SalvarAtendimento(atual);
            NovoAtendimento();
            CarregarHistorico();
            abas.SelectedIndex = 0;
            txtCliente.Focus();
        }

        void AtualizarPc_Click(object sender, RoutedEventArgs e)
        {
            if (atual.Pc != null && !string.Equals(atual.Pc.Computador, Environment.MachineName, StringComparison.OrdinalIgnoreCase))
            {
                var r = MessageBox.Show("Este atendimento é de outro computador (" + atual.Pc.Computador + ").\n\n" +
                    "Trocar pelas informações DESTE computador?", Marca.Nome, MessageBoxButton.YesNo, MessageBoxImage.Question);
                if (r != MessageBoxResult.Yes) return;
            }
            LerPc(atual);
        }

        // ------------------------------------------------------------------
        // Ferramentas (scripts)
        // ------------------------------------------------------------------
        async void Executar_Click(object sender, RoutedEventArgs e)
        {
            var f = (Ferramenta)((Button)sender).Tag;
            if (f.ExigePrevia)
            {
                await AplicarComPrevia(f);
                return;
            }
            await RodarFerramenta(f, true);
        }

        // Resultado de uma ferramenta: o serviço registrado no atendimento e o código de saída
        class Execucao
        {
            public AcaoRealizada Acao;
            public int Codigo;
        }

        // Roda a ferramenta e registra no atendimento. Devolve null se não chegou a rodar.
        async Task<Execucao> RodarFerramenta(Ferramenta f, bool confirmar, bool atualizarEstado = true)
        {
            if (Ferramentas.PastaScripts == null)
            {
                MessageBox.Show("Não encontrei os scripts do kit (.ps1).\n\nColoque o AGVexa.exe na mesma pasta dos scripts.",
                    Marca.Nome, MessageBoxButton.OK, MessageBoxImage.Warning);
                return null;
            }
            if (confirmar && f.Confirmacao != null &&
                MessageBox.Show(f.Confirmacao, Marca.Nome, MessageBoxButton.YesNo, MessageBoxImage.Question) != MessageBoxResult.Yes)
            {
                return null;
            }

            var alvo = atual;
            var acao = new AcaoRealizada
            {
                Ferramenta = f.Titulo,
                Inicio = DateTime.Now.ToString("dd/MM/yyyy HH:mm"),
                Situacao = "Em andamento (na janela do PowerShell)"
            };
            alvo.Acoes.Add(acao);
            acoes.Add(acao);
            if (!SalvarAtendimento(alvo)) return null;

            int codigo;
            ferramentasRodando++;
            try
            {
                codigo = await Ferramentas.Executar(f, Armazenamento.PastaDo(alvo));
            }
            catch (Exception ex)
            {
                acao.Situacao = "Não iniciou: " + ex.Message;
                SalvarAtendimento(alvo, false);
                return null;
            }
            finally
            {
                ferramentasRodando--;
            }

            acao.Fim = DateTime.Now.ToString("dd/MM/yyyy HH:mm");
            acao.Situacao = codigo == Ferramentas.JanelaFechada ? "Interrompido (janela fechada antes do fim)" : "Concluído";
            SalvarAtendimento(alvo, false);
            if (alvo == atual) CarregarHistorico();
            // O que mudou no PC aparece na aba Alterações
            if (atualizarEstado && estadoKit != null && alvo == atual) await CarregarEstado(false);
            return new Execucao { Acao = acao, Codigo = codigo };
        }

        // ------------------------------------------------------------------
        // Alterações: prévia, backup com restauração individual e diário (E9)
        // ------------------------------------------------------------------
        EstadoKit estadoKit;
        bool lendoEstado;

        async Task<EstadoKit> CarregarEstado(bool avisarErro)
        {
            if (lendoEstado) return estadoKit;
            if (Ferramentas.PastaScripts == null)
            {
                txtEstadoInfo.Text = "Scripts do kit não encontrados.";
                return null;
            }
            lendoEstado = true;
            txtEstadoInfo.Text = "Lendo o estado deste PC (janela minimizada do PowerShell, só leitura)...";
            try
            {
                var est = await LeitorEstado.Gerar(Armazenamento.PastaDo(atual));
                MostrarEstado(est);
                return est;
            }
            catch (Exception ex)
            {
                txtEstadoInfo.Text = "Não foi possível ler o estado: " + ex.Message;
                if (avisarErro)
                {
                    MessageBox.Show("Não foi possível ler o estado deste PC:\n\n" + ex.Message, Marca.Nome,
                        MessageBoxButton.OK, MessageBoxImage.Warning);
                }
                return null;
            }
            finally
            {
                lendoEstado = false;
            }
        }

        void MostrarEstado(EstadoKit est)
        {
            estadoKit = est;
            var grupos = est.Grupos();
            listaPrevia.ItemsSource = est.Previa;
            listaBackup.ItemsSource = grupos;
            var diario = new List<LinhaDiario>(est.Diario);
            diario.Reverse();
            listaDiario.ItemsSource = diario;
            DateTime gerado;
            string quando = DateTime.TryParse(est.Gerado, out gerado) ? gerado.ToString("dd/MM/yyyy HH:mm:ss") : est.Gerado;
            txtEstadoInfo.Text = "   Lido em " + quando + " (" + est.Computador + "): " + est.ItensAlterar() + " de " + est.Previa.Count +
                " itens da prévia seriam alterados; " + grupos.Count + " ajustes no backup; " + est.Diario.Count + " linhas no diário.";
            txtEstadoAvisos.Text = est.Avisos();
        }

        async void LerEstado_Click(object sender, RoutedEventArgs e)
        {
            await CarregarEstado(true);
        }

        async void AplicarRecomendado_Click(object sender, RoutedEventArgs e)
        {
            var f = Ferramentas.Lista.FirstOrDefault(x => x.ExigePrevia);
            if (f != null) await AplicarComPrevia(f);
        }

        // Otimização recomendada: mostra a prévia na aba Alterações e só então pergunta
        async Task AplicarComPrevia(Ferramenta f)
        {
            abas.SelectedItem = abaAlteracoes;
            var est = await CarregarEstado(false);
            string pergunta;
            if (est == null)
            {
                pergunta = "Não foi possível ler a prévia neste PC.\n\nA prévia de cada ajuste também aparece na janela do PowerShell, " +
                    "antes de ser aplicada. Aplicar a otimização recomendada mesmo assim?";
            }
            else
            {
                pergunta = "Prévia na aba Alterações: " + est.ItensAlterar() + " de " + est.Previa.Count +
                    " itens do catálogo seriam alterados (os outros já estão assim ou não se aplicam a este PC).\n\n" +
                    "Serviços, tarefas agendadas, limpeza e disco também fazem parte e aparecem na janela do PowerShell e no log.\n\n" +
                    "É criado um ponto de restauração antes, e cada ajuste pode ser desfeito na aba Alterações.\n\n" +
                    "Aplicar a otimização recomendada?";
            }
            if (MessageBox.Show(pergunta, Marca.Nome, MessageBoxButton.YesNo, MessageBoxImage.Question, MessageBoxResult.No) != MessageBoxResult.Yes)
            {
                return;
            }
            await RodarFerramenta(f, false);
        }

        GrupoBackup GrupoSelecionado()
        {
            var g = listaBackup.SelectedItem as GrupoBackup;
            if (g == null)
            {
                MessageBox.Show(estadoKit == null ? "Clique em \"Ler o estado deste PC\" primeiro." : "Selecione um ajuste na lista do backup.",
                    Marca.Nome, MessageBoxButton.OK, MessageBoxImage.Information);
            }
            return g;
        }

        void VerItensGrupo_Click(object sender, RoutedEventArgs e)
        {
            var g = GrupoSelecionado();
            if (g == null) return;
            MessageBox.Show(g.Grupo + " (" + g.Script + ")\n\n" + g.ItensTexto(), Marca.Nome, MessageBoxButton.OK, MessageBoxImage.Information);
        }

        async void RestaurarGrupo_Click(object sender, RoutedEventArgs e)
        {
            var g = GrupoSelecionado();
            if (g == null) return;
            string itens = g.ItensTexto();
            if (itens.Length > 1500) itens = itens.Substring(0, 1500) + "\n...";
            var r = MessageBox.Show("Restaurar só este ajuste do " + g.Script + "?\n\n" + g.Grupo + " (" + g.Quantidade + " itens)\n\n" +
                "Voltam aos valores originais:\n" + itens, Marca.Nome, MessageBoxButton.YesNo, MessageBoxImage.Question, MessageBoxResult.No);
            if (r != MessageBoxResult.Yes) return;

            var f = new Ferramenta
            {
                Titulo = "Restaurar: " + g.Grupo,
                Script = g.Script + ".ps1",
                Argumentos = "-Restaurar -Grupo " + Ferramentas.Aspas(g.Grupo)
            };
            var execucao = await RodarFerramenta(f, false, false);
            if (execucao == null) return;

            // Confere no backup: o ajuste só sai dele quando todos os itens voltaram
            var est = await CarregarEstado(false);
            bool continua = est != null && est.Grupos().Any(x => x.Script == g.Script && x.Grupo == g.Grupo);
            string situacao;
            if (execucao.Codigo == Ferramentas.JanelaFechada) situacao = "Interrompido (janela fechada antes do fim)";
            else if (est == null) situacao = "Concluído (não foi possível conferir o backup)";
            else if (execucao.Codigo != 0 || continua) situacao = "Restauração INCOMPLETA: o ajuste continua no backup (veja o log)";
            else situacao = "Restaurado (saiu do backup)";
            execucao.Acao.Situacao = situacao;
            SalvarAtendimento(atual, false);
        }

        // ------------------------------------------------------------------
        // Relatório
        // ------------------------------------------------------------------
        void GerarRelatorio_Click(object sender, RoutedEventArgs e)
        {
            if (!SalvarAtendimento(atual)) return;
            try
            {
                string arquivo = Relatorio.Gerar(atual, Armazenamento.PastaDo(atual));
                Abrir(arquivo);
                txtRelatorioInfo.Text = "Relatório salvo em: " + arquivo +
                    "\nPara mandar em PDF: no navegador, aperte Ctrl+P e escolha \"Salvar como PDF\".";
                CarregarHistorico();
            }
            catch (Exception ex)
            {
                MessageBox.Show("Não foi possível gerar o relatório:\n\n" + ex.Message, Marca.Nome,
                    MessageBoxButton.OK, MessageBoxImage.Warning);
            }
        }

        void AbrirPasta_Click(object sender, RoutedEventArgs e)
        {
            if (!SalvarAtendimento(atual)) return;
            Abrir(Armazenamento.PastaDo(atual));
        }

        static void Abrir(string caminho)
        {
            Process.Start(new ProcessStartInfo(caminho) { UseShellExecute = true });
        }

        // ------------------------------------------------------------------
        // Histórico
        // ------------------------------------------------------------------
        void CarregarHistorico()
        {
            historico = Armazenamento.Listar();
            FiltrarHistorico();
        }

        void FiltrarHistorico()
        {
            string busca = txtBusca.Text.Trim();
            if (busca.Length == 0)
            {
                listaHistorico.ItemsSource = historico;
                return;
            }
            listaHistorico.ItemsSource = historico.Where(a =>
                Contem(a.Cliente, busca) || Contem(a.Telefone, busca) || Contem(a.Equipamento, busca) || Contem(a.DataTexto, busca)).ToList();
        }

        static bool Contem(string texto, string busca)
        {
            return texto != null && texto.IndexOf(busca, StringComparison.CurrentCultureIgnoreCase) >= 0;
        }

        Atendimento Selecionado()
        {
            var a = listaHistorico.SelectedItem as Atendimento;
            if (a == null)
            {
                MessageBox.Show("Selecione um atendimento na lista.", Marca.Nome, MessageBoxButton.OK, MessageBoxImage.Information);
            }
            return a;
        }

        void AbrirAtendimento(Atendimento selecionado)
        {
            if (selecionado.Id == atual.Id)
            {
                abas.SelectedIndex = 0;
                return;
            }
            LerFormulario();
            if (atual.TemDados) SalvarAtendimento(atual);
            try
            {
                atual = Armazenamento.Carregar(Path.Combine(Armazenamento.PastaBase, selecionado.NomePasta));
            }
            catch (Exception ex)
            {
                MessageBox.Show("Não foi possível abrir o atendimento:\n\n" + ex.Message, Marca.Nome,
                    MessageBoxButton.OK, MessageBoxImage.Warning);
                return;
            }
            MostrarAtendimento();
            if (atual.Pc == null) LerPc(atual);
            abas.SelectedIndex = 0;
        }

        void AbrirAtendimento_Click(object sender, RoutedEventArgs e)
        {
            var a = Selecionado();
            if (a != null) AbrirAtendimento(a);
        }

        void Historico_DoubleClick(object sender, MouseButtonEventArgs e)
        {
            var a = listaHistorico.SelectedItem as Atendimento;
            if (a != null) AbrirAtendimento(a);
        }

        void VerRelatorio_Click(object sender, RoutedEventArgs e)
        {
            var a = Selecionado();
            if (a == null) return;
            string arquivo = Path.Combine(Armazenamento.PastaBase, a.NomePasta, "relatorio.html");
            if (File.Exists(arquivo)) Abrir(arquivo);
            else MessageBox.Show("Este atendimento ainda não tem relatório. Abra o atendimento e use \"Gerar e abrir relatório\".",
                Marca.Nome, MessageBoxButton.OK, MessageBoxImage.Information);
        }

        void AbrirPastaHistorico_Click(object sender, RoutedEventArgs e)
        {
            var a = Selecionado();
            if (a != null) Abrir(Path.Combine(Armazenamento.PastaBase, a.NomePasta));
        }

        void AtualizarHistorico_Click(object sender, RoutedEventArgs e)
        {
            CarregarHistorico();
        }

        void Busca_TextChanged(object sender, TextChangedEventArgs e)
        {
            FiltrarHistorico();
        }

        // ------------------------------------------------------------------
        void Janela_Closing(object sender, CancelEventArgs e)
        {
            if (ferramentasRodando > 0)
            {
                var r = MessageBox.Show("Ainda há ferramentas rodando. As janelas do PowerShell continuam abertas, " +
                    "mas o fim delas não será registrado no atendimento.\n\nFechar mesmo assim?", Marca.Nome,
                    MessageBoxButton.YesNo, MessageBoxImage.Warning);
                if (r != MessageBoxResult.Yes)
                {
                    e.Cancel = true;
                    return;
                }
            }
            LerFormulario();
            if (atual.TemDados) SalvarAtendimento(atual, false);
        }
    }
}
