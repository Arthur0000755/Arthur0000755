using System;
using System.IO;
using System.Windows;
using System.Windows.Threading;

namespace AGVexa
{
    public partial class App : Application
    {
        // Qualquer erro inesperado vira uma mensagem (e fica num log), em vez de fechar o programa
        void App_DispatcherUnhandledException(object sender, DispatcherUnhandledExceptionEventArgs e)
        {
            try
            {
                string log = Path.Combine(Armazenamento.PastaBase, "erros.txt");
                File.AppendAllText(log, DateTime.Now.ToString("dd/MM/yyyy HH:mm:ss") + "  " + e.Exception + Environment.NewLine + Environment.NewLine);
            }
            catch
            {
            }
            MessageBox.Show("Ocorreu um erro inesperado:\n\n" + e.Exception.Message, Marca.Nome,
                MessageBoxButton.OK, MessageBoxImage.Error);
            e.Handled = true;
        }
    }
}
