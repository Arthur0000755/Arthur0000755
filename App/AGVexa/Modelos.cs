using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Runtime.Serialization;
using System.Text;

namespace AGVexa
{
    [DataContract]
    public class InfoPC
    {
        [DataMember] public string Computador { get; set; }
        [DataMember] public string Modelo { get; set; }
        [DataMember] public string Windows { get; set; }
        [DataMember] public string Processador { get; set; }
        [DataMember] public string PlacaMae { get; set; }
        [DataMember] public string Memoria { get; set; }
        [DataMember] public string PlacaVideo { get; set; }
        [DataMember] public List<string> Discos { get; set; }

        // Pares (nome, valor) na ordem em que aparecem na tela e no relatório
        public List<KeyValuePair<string, string>> Itens()
        {
            var lista = new List<KeyValuePair<string, string>>();
            lista.Add(new KeyValuePair<string, string>("Computador", Computador));
            lista.Add(new KeyValuePair<string, string>("Fabricante / modelo", Modelo));
            lista.Add(new KeyValuePair<string, string>("Windows", Windows));
            lista.Add(new KeyValuePair<string, string>("Processador", Processador));
            lista.Add(new KeyValuePair<string, string>("Placa-mãe", PlacaMae));
            lista.Add(new KeyValuePair<string, string>("Memória RAM", Memoria));
            lista.Add(new KeyValuePair<string, string>("Placa de vídeo", PlacaVideo));
            lista.Add(new KeyValuePair<string, string>("Discos", Discos == null ? "" : string.Join("\n", Discos)));
            return lista;
        }

        public string Resumo()
        {
            var sb = new StringBuilder();
            foreach (var item in Itens())
            {
                if (string.IsNullOrWhiteSpace(item.Value)) continue;
                if (item.Value.Contains("\n"))
                {
                    sb.AppendLine(item.Key + ":");
                    foreach (var linha in item.Value.Split('\n')) sb.AppendLine("   • " + linha);
                }
                else
                {
                    sb.AppendLine(item.Key + ": " + item.Value);
                }
            }
            return sb.ToString().TrimEnd();
        }
    }

    // Um serviço executado no atendimento (cada ferramenta rodada)
    [DataContract]
    public class AcaoRealizada : INotifyPropertyChanged
    {
        string fim;
        string situacao;

        [DataMember] public string Ferramenta { get; set; }
        [DataMember] public string Inicio { get; set; }

        [DataMember]
        public string Fim
        {
            get { return fim; }
            set { fim = value; Avisar("Fim"); }
        }

        [DataMember]
        public string Situacao
        {
            get { return situacao; }
            set { situacao = value; Avisar("Situacao"); }
        }

        public event PropertyChangedEventHandler PropertyChanged;

        void Avisar(string propriedade)
        {
            var h = PropertyChanged;
            if (h != null) h(this, new PropertyChangedEventArgs(propriedade));
        }
    }

    [DataContract]
    public class Atendimento
    {
        [DataMember] public string Id { get; set; }
        [DataMember] public DateTime Data { get; set; }
        [DataMember] public string Cliente { get; set; }
        [DataMember] public string Telefone { get; set; }
        [DataMember] public string Equipamento { get; set; }
        [DataMember] public string Problema { get; set; }
        [DataMember] public string Observacoes { get; set; }
        [DataMember] public List<string> Recomendacoes { get; set; }
        [DataMember] public List<AcaoRealizada> Acoes { get; set; }
        [DataMember] public InfoPC Pc { get; set; }
        // Nome da pasta dentro de "Atendimentos" (só o nome: a letra do pendrive muda)
        [DataMember] public string NomePasta { get; set; }

        public Atendimento()
        {
            Id = Guid.NewGuid().ToString("N");
            Data = DateTime.Now;
            Garantir();
        }

        // O leitor de JSON não chama o construtor: garante as listas depois de carregar
        public void Garantir()
        {
            if (Recomendacoes == null) Recomendacoes = new List<string>();
            if (Acoes == null) Acoes = new List<AcaoRealizada>();
        }

        public bool TemDados
        {
            get { return !string.IsNullOrWhiteSpace(Cliente) || (Acoes != null && Acoes.Count > 0); }
        }

        // Usados na lista do histórico
        public string DataTexto { get { return Data.ToString("dd/MM/yyyy HH:mm"); } }
        public string ClienteTexto { get { return string.IsNullOrWhiteSpace(Cliente) ? "(sem nome)" : Cliente; } }
        public int QtdServicos { get { return Acoes == null ? 0 : Acoes.Count; } }
    }

    // Uma medição do fps-historico.json gravado pelo Otimizar-Jogos.ps1
    [DataContract]
    public class MedicaoFps
    {
        [DataMember] public string Jogo { get; set; }
        [DataMember] public string Rotulo { get; set; }
        [DataMember] public string Data { get; set; }
        [DataMember] public double FpsMedio { get; set; }
        [DataMember] public double Low1 { get; set; }
        [DataMember] public double Segundos { get; set; }
    }
}
