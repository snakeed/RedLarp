<#
.SYNOPSIS
    RedLarp: launcher com janela (WPF). Perfis, combinações salvas, teste A/B guiado (flag, série ou duas
    combinações) e histórico. pt-BR e en.

.DESCRIPTION
    Aberto pelo redlarp.cmd. Mesma lógica e mesmo estado do CLI (redlarp-cli.cmd): bin\redlarp-core.psm1,
    bin\redlarp-flags.psd1, bin\redlarp-strings.psd1, data\ e logs\.
    Modo simples (pacote stable: bin\redlarp-mode.txt = simple): perfis Estável/Seguro/Captura de crash,
    console, World menu e Jogar. Modo completo: todas as abas. O botão no topo troca de modo.

.PARAMETER DryRun
    Não inicia o jogo: mostra o ambiente e registra uma partida simulada.
.PARAMETER Screenshot
    Abre a janela, grava um PNG nesse caminho e fecha.
.PARAMETER SmokeTest
    Monta a janela, exercita perfis, combinações, séries e idiomas em dry run, sem mostrar nada, e sai.
#>
[CmdletBinding()]
param([switch]$DryRun, [switch]$SmokeTest, [string]$Screenshot = '', [ValidateSet('', 'profiles', 'combo', 'ab', 'history')][string]$Tab = '', [ValidateSet('', 'simple', 'full')][string]$Mode = '', [ValidateSet('', 'auto', 'pt-BR', 'en')][string]$Lang = '')
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Xaml
Import-Module (Join-Path $PSScriptRoot 'redlarp-core.psm1') -Force -DisableNameChecking
$R = Initialize-Redlarp -Bin $PSScriptRoot -Lang $Lang
if ($Mode) { $R.Mode = $Mode }

if (-not ('RlFlagRow' -as [type])) {
    Add-Type -TypeDefinition @'
public class RlFlagRow {
    public bool On { get; set; }
    public bool Enabled { get; set; }
    public string Auto { get; set; }
    public string Id { get; set; }
    public string GroupLabel { get; set; }
    public string GroupKey { get; set; }
    public string AreaKey { get; set; }
    public string AreaLabel { get; set; }
    public string Other { get; set; }
    public int Sort { get; set; }
    public string Risk { get; set; }
    public string RiskKey { get; set; }
    public string State { get; set; }
    public string StateKey { get; set; }
    public string Short { get; set; }
    public string Recompile { get; set; }
    public bool Advanced { get; set; }
}
public class RlItem {
    public string Key { get; set; }
    public string Name { get; set; }
    public string About { get; set; }
    public string Kind { get; set; }
}
'@
}

# ===================================================================================== XAML
$logoMark = @'
<Canvas Width="320" Height="320" xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation">
  <Canvas.Resources>
    <LinearGradientBrush x:Key="top" StartPoint="0,0" EndPoint="0,1" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"><GradientStop Color="#F7F3F4" Offset="0"/><GradientStop Color="#D2C9CE" Offset="1"/></LinearGradientBrush>
    <LinearGradientBrush x:Key="left" StartPoint="0,0" EndPoint="0,1" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"><GradientStop Color="#FF3B5C" Offset="0"/><GradientStop Color="#C91834" Offset="1"/></LinearGradientBrush>
    <LinearGradientBrush x:Key="right" StartPoint="0,0" EndPoint="0,1" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"><GradientStop Color="#9E132B" Offset="0"/><GradientStop Color="#590C1B" Offset="1"/></LinearGradientBrush>
    <LinearGradientBrush x:Key="core" StartPoint="0,0" EndPoint="0,1" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"><GradientStop Color="#FF6B84" Offset="0"/><GradientStop Color="#E8233F" Offset="1"/></LinearGradientBrush>
  </Canvas.Resources>
  <Polygon Points="160,46 259,103 259,217 160,274 61,217 61,103" Fill="#26141C"/>
  <Polygon Points="160,54 252,107 160,160 68,107" Fill="{StaticResource top}"/>
  <Polygon Points="68,107 160,160 160,266 68,213" Fill="{StaticResource left}"/>
  <Polygon Points="252,107 252,213 160,266 160,160" Fill="{StaticResource right}"/>
  <Polygon Points="160,106 207,133 207,187 160,214 113,187 113,133" Fill="#141016"/>
  <Polygon Points="160,122 193,141 193,179 160,198 127,179 127,141" Fill="{StaticResource core}"/>
</Canvas>
'@

$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="RedLarp" Width="1200" Height="820" MinWidth="900" MinHeight="600"
        WindowStartupLocation="CenterScreen" Background="#120F12" Foreground="#F7F3F4" FontFamily="Segoe UI" FontSize="13">
  <Window.Resources>
    <SolidColorBrush x:Key="Surface" Color="#1C171D"/>
    <SolidColorBrush x:Key="Surface2" Color="#26141C"/>
    <SolidColorBrush x:Key="Line" Color="#3D202A"/>
    <SolidColorBrush x:Key="Accent" Color="#E8233F"/>
    <SolidColorBrush x:Key="Muted" Color="#A9A1A7"/>
    <Style TargetType="CheckBox"><Setter Property="Foreground" Value="#F7F3F4"/><Setter Property="Margin" Value="0,0,14,0"/><Setter Property="VerticalAlignment" Value="Center"/></Style>
    <Style TargetType="RadioButton"><Setter Property="Foreground" Value="#F7F3F4"/><Setter Property="Margin" Value="0,0,14,0"/><Setter Property="VerticalAlignment" Value="Center"/></Style>
    <Style TargetType="Label"><Setter Property="Foreground" Value="#A9A1A7"/><Setter Property="VerticalAlignment" Value="Center"/></Style>
    <Style TargetType="Button">
      <Setter Property="Background" Value="#26141C"/><Setter Property="Foreground" Value="#F7F3F4"/>
      <Setter Property="BorderBrush" Value="#3D202A"/><Setter Property="Padding" Value="12,5"/><Setter Property="Margin" Value="0,0,8,0"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="b" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="1" CornerRadius="6" Padding="{TemplateBinding Padding}">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="BorderBrush" Value="#E8233F"/></Trigger>
              <Trigger Property="IsEnabled" Value="False"><Setter TargetName="b" Property="Opacity" Value="0.4"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="Primary" TargetType="Button" BasedOn="{StaticResource {x:Type Button}}">
      <Setter Property="Background" Value="#E8233F"/><Setter Property="BorderBrush" Value="#FF6B84"/>
      <Setter Property="FontSize" Value="17"/><Setter Property="FontWeight" Value="SemiBold"/><Setter Property="Padding" Value="34,10"/>
    </Style>
    <Style TargetType="TabItem">
      <Setter Property="Foreground" Value="#A9A1A7"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="TabItem">
            <Border x:Name="b" Padding="16,8" Margin="0,0,4,0" Background="Transparent" BorderThickness="0,0,0,3" BorderBrush="Transparent">
              <ContentPresenter ContentSource="Header" TextElement.FontSize="14"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsSelected" Value="True"><Setter TargetName="b" Property="BorderBrush" Value="#E8233F"/><Setter Property="Foreground" Value="#F7F3F4"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style TargetType="DataGrid">
      <Setter Property="Background" Value="#1C171D"/><Setter Property="Foreground" Value="#F7F3F4"/><Setter Property="BorderBrush" Value="#3D202A"/>
      <Setter Property="RowBackground" Value="#1C171D"/><Setter Property="AlternatingRowBackground" Value="#211A21"/>
      <Setter Property="HorizontalGridLinesBrush" Value="#2A2028"/><Setter Property="VerticalGridLinesBrush" Value="Transparent"/>
      <Setter Property="HeadersVisibility" Value="Column"/><Setter Property="CanUserAddRows" Value="False"/><Setter Property="CanUserDeleteRows" Value="False"/>
      <Setter Property="SelectionMode" Value="Single"/>
    </Style>
    <Style TargetType="DataGridColumnHeader"><Setter Property="Background" Value="#26141C"/><Setter Property="Foreground" Value="#A9A1A7"/><Setter Property="Padding" Value="6,4"/><Setter Property="BorderBrush" Value="#3D202A"/><Setter Property="BorderThickness" Value="0,0,1,1"/></Style>
    <Style TargetType="DataGridCell">
      <Setter Property="BorderThickness" Value="0"/>
      <Style.Triggers><Trigger Property="IsSelected" Value="True"><Setter Property="Background" Value="#4A1A26"/><Setter Property="Foreground" Value="#F7F3F4"/></Trigger></Style.Triggers>
    </Style>
    <Style TargetType="ComboBox"><Setter Property="Foreground" Value="#120F12"/><Setter Property="Height" Value="26"/></Style>
    <Style TargetType="ListBox"><Setter Property="Background" Value="Transparent"/><Setter Property="BorderThickness" Value="0"/><Setter Property="Foreground" Value="#F7F3F4"/></Style>
    <Style TargetType="TextBox"><Setter Property="Background" Value="#1C171D"/><Setter Property="Foreground" Value="#F7F3F4"/><Setter Property="BorderBrush" Value="#3D202A"/><Setter Property="CaretBrush" Value="#F7F3F4"/><Setter Property="Padding" Value="4,3"/></Style>
    <DataTemplate x:Key="CardTemplate">
      <Border Background="#1C171D" BorderBrush="#3D202A" BorderThickness="1" CornerRadius="8" Padding="14,10" Margin="0,0,0,8">
        <StackPanel>
          <TextBlock Text="{Binding Name}" FontSize="15" FontWeight="SemiBold"/>
          <TextBlock Text="{Binding About}" Foreground="#A9A1A7" TextWrapping="Wrap" Margin="0,3,0,0"/>
        </StackPanel>
      </Border>
    </DataTemplate>
    <Style x:Key="CardItem" TargetType="ListBoxItem">
      <Setter Property="HorizontalContentAlignment" Value="Stretch"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ListBoxItem">
            <Border x:Name="o" BorderThickness="2" BorderBrush="Transparent" CornerRadius="10"><ContentPresenter/></Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsSelected" Value="True"><Setter TargetName="o" Property="BorderBrush" Value="#E8233F"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
  </Window.Resources>

  <Grid Margin="18,12,18,12">
    <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>

    <!-- Cabeçalho: marca + wordmark (assets/banner.svg do RedLarp) -->
    <DockPanel Grid.Row="0" Margin="0,0,0,10">
      <StackPanel DockPanel.Dock="Right" Orientation="Horizontal" VerticalAlignment="Center">
        <ComboBox x:Name="LangBox" Width="150" Margin="0,0,8,0"/>
        <Button x:Name="ModeBtn"/>
      </StackPanel>
      <Viewbox x:Name="MarkBox" Height="62" Margin="0,0,10,0"/>
      <StackPanel VerticalAlignment="Center">
        <Viewbox Height="30" HorizontalAlignment="Left">
          <Canvas Width="600" Height="86">
            <Canvas.Resources>
              <Style TargetType="Path"><Setter Property="StrokeThickness" Value="13"/><Setter Property="StrokeStartLineCap" Value="Round"/><Setter Property="StrokeEndLineCap" Value="Round"/><Setter Property="StrokeLineJoin" Value="Round"/></Style>
            </Canvas.Resources>
            <Canvas Canvas.Left="7" Canvas.Top="7">
              <Path Stroke="#E8233F" Data="M0 72V0H26C40 0 48 8 48 20S40 40 26 40H0M26 40L48 72"/>
              <Path Stroke="#E8233F" Data="M132 0H88V72H132M88 36H124"/>
              <Path Stroke="#E8233F" Data="M172 0H190C213 0 226 14 226 36S213 72 190 72H172Z"/>
              <Path Stroke="#F7F3F4" Data="M270 0V72H314"/>
              <Path Stroke="#F7F3F4" Data="M354 72L380 0L406 72M364 46H396"/>
              <Path Stroke="#F7F3F4" Data="M446 72V0H472C486 0 494 8 494 20S486 40 472 40H446M472 40L494 72"/>
              <Path Stroke="#F7F3F4" Data="M534 72V0H560C574 0 582 8 582 20S574 40 560 40H534"/>
            </Canvas>
          </Canvas>
        </Viewbox>
        <TextBlock Tag="t:tagline" Foreground="#A9A1A7" Margin="2,4,0,0"/>
        <TextBlock x:Name="MachineText" Foreground="#6E6670" FontSize="11" Margin="2,2,0,0"/>
      </StackPanel>
    </DockPanel>

    <!-- Modo simples -->
    <Grid x:Name="SimplePanel" Grid.Row="1">
      <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="320"/></Grid.ColumnDefinitions>
      <StackPanel Grid.Column="0" Margin="0,4,18,0">
        <TextBlock Tag="t:simple.title" FontSize="20" FontWeight="SemiBold" Margin="0,0,0,4"/>
        <TextBlock Tag="t:simple.hint" Foreground="#A9A1A7" TextWrapping="Wrap" Margin="0,0,0,12"/>
        <ListBox x:Name="SimpleList" ItemTemplate="{StaticResource CardTemplate}" ItemContainerStyle="{StaticResource CardItem}"/>
      </StackPanel>
      <Border Grid.Column="1" Background="#1C171D" BorderBrush="#3D202A" BorderThickness="1" CornerRadius="10" Padding="16">
        <StackPanel>
          <TextBlock Tag="t:simple.last" FontWeight="SemiBold"/>
          <TextBlock x:Name="SimpleSummary" TextWrapping="Wrap" Foreground="#A9A1A7" Margin="0,6,0,14"/>
          <Button x:Name="SimpleReport" Tag="t:btn.ziplogs" HorizontalAlignment="Left" Margin="0,0,0,8"/>
          <Button x:Name="SimpleLogs" Tag="t:btn.openlogs" HorizontalAlignment="Left"/>
          <TextBlock Tag="t:simple.reporthint" TextWrapping="Wrap" Foreground="#A9A1A7" Margin="0,12,0,0" FontSize="12"/>
        </StackPanel>
      </Border>
    </Grid>

    <!-- Modo completo -->
    <TabControl x:Name="Tabs" Grid.Row="1" Background="Transparent" BorderThickness="0" Padding="0,10,0,0">
      <TabItem x:Name="TabProfiles" Tag="t:tab.profiles">
        <Grid>
          <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
          <DockPanel Grid.Column="0" Margin="0,0,10,0">
            <TextBlock DockPanel.Dock="Top" Tag="t:profiles.builtin" Foreground="#A9A1A7" Margin="0,0,0,6"/>
            <ListBox x:Name="ProfileList" ItemTemplate="{StaticResource CardTemplate}" ItemContainerStyle="{StaticResource CardItem}" ScrollViewer.HorizontalScrollBarVisibility="Disabled"/>
          </DockPanel>
          <DockPanel Grid.Column="1" Margin="10,0,0,0">
            <TextBlock DockPanel.Dock="Top" Tag="t:profiles.combos" Foreground="#A9A1A7" Margin="0,0,0,6"/>
            <ListBox x:Name="ComboCardList" ItemTemplate="{StaticResource CardTemplate}" ItemContainerStyle="{StaticResource CardItem}" ScrollViewer.HorizontalScrollBarVisibility="Disabled"/>
          </DockPanel>
        </Grid>
      </TabItem>

      <TabItem x:Name="TabCombo" Tag="t:tab.combo">
        <DockPanel>
          <WrapPanel DockPanel.Dock="Top" Margin="0,0,0,8">
            <Label Tag="t:combo.label"/>
            <ComboBox x:Name="ComboBox" Width="200" Margin="0,0,10,0" VerticalAlignment="Center"/>
            <Button x:Name="BtnComboNew" Tag="t:btn.combo.new"/>
            <Button x:Name="BtnComboSaveAs" Tag="t:btn.combo.saveas"/>
            <Button x:Name="BtnComboRename" Tag="t:btn.combo.rename"/>
            <Button x:Name="BtnComboDelete" Tag="t:btn.combo.delete"/>
            <Button x:Name="BtnComboImport" Tag="t:btn.combo.import"/>
            <Button x:Name="BtnComboExport" Tag="t:btn.combo.export"/>
          </WrapPanel>
          <WrapPanel DockPanel.Dock="Top" Margin="0,0,0,8">
            <Button x:Name="BtnNext" Tag="t:btn.next"/>
            <Button x:Name="BtnStable" Tag="t:btn.stable"/>
            <CheckBox x:Name="ShowAdvanced" Tag="t:chk.advanced" Margin="10,0,14,0"/>
            <Label Tag="t:flags.groupby" VerticalAlignment="Center"/>
            <ComboBox x:Name="GroupByBox" Width="120" Margin="0,0,14,0" VerticalAlignment="Center"/>
            <Label Tag="t:flags.area" VerticalAlignment="Center"/>
            <ComboBox x:Name="AreaBox" Width="190" VerticalAlignment="Center"/>
          </WrapPanel>
          <Border x:Name="WarnBar" DockPanel.Dock="Top" Background="#3A2A10" CornerRadius="6" Padding="10,6" Margin="0,0,0,8" Visibility="Collapsed">
            <TextBlock x:Name="WarnText" TextWrapping="Wrap" Foreground="#FFD27A"/>
          </Border>
          <Grid>
            <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="340"/></Grid.ColumnDefinitions>
            <DataGrid x:Name="FlagGrid" Grid.Column="0" AutoGenerateColumns="False" IsReadOnly="True" Margin="0,0,10,0">
              <DataGrid.GroupStyle>
                <GroupStyle>
                  <GroupStyle.HeaderTemplate>
                    <DataTemplate><TextBlock Text="{Binding Name}" FontWeight="SemiBold" Foreground="#FF6B84" Margin="4,10,0,4"/></DataTemplate>
                  </GroupStyle.HeaderTemplate>
                </GroupStyle>
              </DataGrid.GroupStyle>
              <DataGrid.RowStyle>
                <Style TargetType="DataGridRow">
                  <Style.Triggers>
                    <DataTrigger Binding="{Binding StateKey}" Value="aprovada"><Setter Property="Foreground" Value="#7BD88F"/></DataTrigger>
                    <DataTrigger Binding="{Binding StateKey}" Value="reprovada"><Setter Property="Foreground" Value="#FF6B84"/></DataTrigger>
                    <DataTrigger Binding="{Binding StateKey}" Value="ausente"><Setter Property="Foreground" Value="#6E6670"/></DataTrigger>
                    <DataTrigger Binding="{Binding Enabled}" Value="False"><Setter Property="Foreground" Value="#6E6670"/></DataTrigger>
                  </Style.Triggers>
                </Style>
              </DataGrid.RowStyle>
              <DataGrid.Columns>
                <DataGridTemplateColumn Width="38">
                  <DataGridTemplateColumn.CellTemplate>
                    <DataTemplate><CheckBox IsChecked="{Binding On, Mode=OneWay}" IsEnabled="{Binding Enabled}" HorizontalAlignment="Center" Margin="0"/></DataTemplate>
                  </DataGridTemplateColumn.CellTemplate>
                </DataGridTemplateColumn>
                <DataGridTextColumn Binding="{Binding Id}" Width="170"/>
                <DataGridTextColumn Binding="{Binding Other}" Width="96"/>
                <DataGridTextColumn Binding="{Binding Risk}" Width="62"/>
                <DataGridTextColumn Binding="{Binding State}" Width="88"/>
                <DataGridTextColumn Binding="{Binding Auto}" Width="56"/>
                <DataGridTextColumn Binding="{Binding Recompile}" Width="76"/>
                <DataGridTextColumn Binding="{Binding Short}" Width="*"/>
              </DataGrid.Columns>
            </DataGrid>
            <Border Grid.Column="1" Background="#1C171D" BorderBrush="#3D202A" BorderThickness="1" CornerRadius="8" Padding="12">
              <ScrollViewer VerticalScrollBarVisibility="Auto">
                <StackPanel>
                  <TextBlock x:Name="DetTitle" FontSize="16" FontWeight="SemiBold" TextWrapping="Wrap"/>
                  <TextBlock x:Name="DetMeta" Foreground="#A9A1A7" TextWrapping="Wrap" Margin="0,4,0,8"/>
                  <TextBlock x:Name="DetLong" TextWrapping="Wrap"/>
                  <TextBlock x:Name="DetLinks" Foreground="#A9A1A7" TextWrapping="Wrap" Margin="0,8,0,8"/>
                  <WrapPanel>
                    <Button x:Name="BtnDoc" Tag="t:btn.doc" Margin="0,0,8,8"/>
                    <Button x:Name="BtnAbFlag" Tag="t:btn.abflag" Margin="0,0,8,8"/>
                  </WrapPanel>
                  <WrapPanel>
                    <Button x:Name="BtnApprove" Tag="t:btn.approve" Margin="0,0,8,8"/>
                    <Button x:Name="BtnReject" Tag="t:btn.reject" Margin="0,0,8,8"/>
                    <Button x:Name="BtnPending" Tag="t:btn.pending" Margin="0,0,8,8"/>
                  </WrapPanel>
                </StackPanel>
              </ScrollViewer>
            </Border>
          </Grid>
        </DockPanel>
      </TabItem>

      <TabItem x:Name="TabAB" Tag="t:tab.ab">
        <Grid>
          <Grid.ColumnDefinitions><ColumnDefinition Width="460"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
          <ScrollViewer Grid.Column="0" VerticalScrollBarVisibility="Auto" Margin="0,0,14,0"><StackPanel Margin="0,0,8,0">
            <TextBlock Tag="t:ab.what" FontWeight="SemiBold" Margin="0,0,0,6"/>
            <RadioButton x:Name="AbModeFlag" GroupName="abmode" Tag="t:ab.mode.flag" IsChecked="True" Margin="0,2"/>
            <ComboBox x:Name="AbFlagBox" Margin="20,4,0,8"/>
            <RadioButton x:Name="AbModeSeries" GroupName="abmode" Tag="t:ab.mode.series" Margin="0,2"/>
            <ComboBox x:Name="AbSeriesBox" Margin="20,4,0,4"/>
            <StackPanel Margin="20,2,0,8">
              <CheckBox x:Name="AbBaseBuild" Tag="t:ab.basebuild" Margin="0,2"/>
              <CheckBox x:Name="AbEnvAb" Tag="t:ab.abenv" Margin="0,2"/>
            </StackPanel>
            <RadioButton x:Name="AbModeCombos" GroupName="abmode" Tag="t:ab.mode.combos" Margin="0,2"/>
            <Grid Margin="20,4,0,8">
              <Grid.ColumnDefinitions><ColumnDefinition Width="22"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
              <Grid.RowDefinitions><RowDefinition/><RowDefinition/></Grid.RowDefinitions>
              <TextBlock Text="A" VerticalAlignment="Center"/><ComboBox x:Name="AbComboA" Grid.Column="1" Margin="0,0,0,4"/>
              <TextBlock Grid.Row="1" Text="B" VerticalAlignment="Center"/><ComboBox x:Name="AbComboB" Grid.Row="1" Grid.Column="1"/>
            </Grid>
            <RadioButton x:Name="AbModeExes" GroupName="abmode" Tag="t:ab.mode.exes" Margin="0,2"/>
            <Grid Margin="20,4,0,8">
              <Grid.ColumnDefinitions><ColumnDefinition Width="22"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
              <Grid.RowDefinitions><RowDefinition/><RowDefinition/></Grid.RowDefinitions>
              <TextBlock Text="A" VerticalAlignment="Center"/><ComboBox x:Name="AbExeA" Grid.Column="1" Margin="0,0,0,4"/>
              <TextBlock Grid.Row="1" Text="B" VerticalAlignment="Center"/><ComboBox x:Name="AbExeB" Grid.Row="1" Grid.Column="1"/>
            </Grid>
            <StackPanel Orientation="Horizontal" Margin="0,4,0,10">
              <Label Tag="t:ab.rounds"/>
              <ComboBox x:Name="AbRounds" Width="60"/>
            </StackPanel>
            <TextBlock Tag="t:ab.sameroute" Foreground="#A9A1A7" TextWrapping="Wrap" Margin="0,0,0,10"/>
            <WrapPanel>
              <Button x:Name="BtnAbBuild" Tag="t:btn.ab.build" Margin="0,0,8,8"/>
              <Button x:Name="BtnAbNext" Tag="t:btn.ab.next" Style="{StaticResource Primary}" FontSize="14" Padding="16,6" Margin="0,0,8,8"/>
            </WrapPanel>
            <WrapPanel>
              <Button x:Name="BtnAbApprove" Tag="t:btn.approve" Margin="0,0,8,8"/>
              <Button x:Name="BtnAbReject" Tag="t:btn.reject" Margin="0,0,8,8"/>
            </WrapPanel>
          </StackPanel></ScrollViewer>
          <DockPanel Grid.Column="1">
            <TextBlock DockPanel.Dock="Top" Tag="t:ab.queue" Foreground="#A9A1A7" Margin="0,0,0,4"/>
            <ListBox x:Name="AbQueue" DockPanel.Dock="Top" Height="190" Background="#1C171D" BorderBrush="#3D202A" BorderThickness="1"/>
            <TextBlock DockPanel.Dock="Top" Tag="t:ab.results" Foreground="#A9A1A7" Margin="0,10,0,4"/>
            <DataGrid x:Name="AbResults" AutoGenerateColumns="True" IsReadOnly="True"/>
          </DockPanel>
        </Grid>
      </TabItem>

      <TabItem x:Name="TabHistory" Tag="t:tab.history">
        <DockPanel>
          <WrapPanel DockPanel.Dock="Top" Margin="0,0,0,8">
            <Label Tag="t:hist.filter"/>
            <TextBox x:Name="HistFilter" Width="220" Margin="0,0,10,0" VerticalAlignment="Center"/>
            <Button x:Name="BtnHistReload" Tag="t:btn.reload"/>
            <Button x:Name="BtnHistLogs" Tag="t:btn.openlogs"/>
            <Button x:Name="BtnHistPlayLog" Tag="t:btn.playlog"/>
            <Button x:Name="BtnHistZip" Tag="t:btn.ziplogs"/>
          </WrapPanel>
          <DataGrid x:Name="HistGrid" AutoGenerateColumns="True" IsReadOnly="True"/>
        </DockPanel>
      </TabItem>
    </TabControl>

    <!-- Barra de baixo: opções da partida, ambiente e Jogar -->
    <Border Grid.Row="2" Background="#1C171D" BorderBrush="#3D202A" BorderThickness="1" CornerRadius="10" Padding="14,10" Margin="0,10,0,0">
      <Grid>
        <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
        <StackPanel Grid.Column="0">
          <WrapPanel>
            <Label Tag="t:opt.console"/>
            <RadioButton x:Name="ConsoleX" GroupName="console" Content="Series X"/>
            <RadioButton x:Name="ConsoleS" GroupName="console" Content="Series S"/>
            <StackPanel x:Name="ExePanel" Orientation="Horizontal">
              <Label Tag="t:opt.exe"/>
              <ComboBox x:Name="ExeBox" Width="230" Margin="0,0,14,0" VerticalAlignment="Center"/>
            </StackPanel>
            <CheckBox x:Name="WorldChk" Tag="t:opt.world"/>
            <CheckBox x:Name="IntroChk" Tag="t:opt.intro"/>
          </WrapPanel>
          <TextBlock x:Name="ExeHint" Foreground="#A9A1A7" FontSize="11" Margin="4,2,0,0" TextWrapping="Wrap"/>
          <TextBlock x:Name="WorldHint" Tag="t:opt.world.hint" Foreground="#A9A1A7" FontSize="11" Margin="4,2,0,0" TextWrapping="Wrap"/>
          <DockPanel x:Name="EnvPanel" Margin="0,8,0,0">
            <Button x:Name="BtnCopyEnv" DockPanel.Dock="Right" Tag="t:btn.copy" VerticalAlignment="Top" Margin="8,0,0,0"/>
            <TextBox x:Name="EnvText" IsReadOnly="True" Height="74" FontFamily="Consolas" FontSize="12" TextWrapping="Wrap" VerticalScrollBarVisibility="Auto"/>
          </DockPanel>
          <TextBlock x:Name="StatusText" Foreground="#FFD27A" TextWrapping="Wrap" Margin="0,6,0,0"/>
        </StackPanel>
        <Button x:Name="PlayBtn" Grid.Column="1" Style="{StaticResource Primary}" VerticalAlignment="Center" Margin="16,0,0,0"/>
      </Grid>
    </Border>
  </Grid>
</Window>
'@

function New-Xaml([string]$text) {
    $reader = [System.Xml.XmlReader]::Create([System.IO.StringReader]::new($text))
    [Windows.Markup.XamlReader]::Load($reader)
}

$W = New-Xaml $xaml
$ui = @{}
foreach ($n in 'LangBox', 'ModeBtn', 'MarkBox', 'SimplePanel', 'SimpleList', 'SimpleSummary', 'SimpleReport', 'SimpleLogs', 'Tabs', 'TabProfiles', 'TabCombo', 'TabAB', 'TabHistory',
    'ProfileList', 'ComboCardList', 'ComboBox', 'BtnComboNew', 'BtnComboSaveAs', 'BtnComboRename', 'BtnComboDelete', 'BtnComboImport', 'BtnComboExport',
    'BtnNext', 'BtnStable', 'ShowAdvanced', 'GroupByBox', 'AreaBox', 'WarnBar', 'WarnText', 'FlagGrid', 'DetTitle', 'DetMeta', 'DetLong', 'DetLinks', 'BtnDoc', 'BtnAbFlag',
    'BtnApprove', 'BtnReject', 'BtnPending', 'AbModeFlag', 'AbFlagBox', 'AbModeSeries', 'AbSeriesBox', 'AbBaseBuild', 'AbEnvAb', 'AbModeCombos', 'AbComboA', 'AbComboB',
    'AbRounds', 'BtnAbBuild', 'BtnAbNext', 'BtnAbApprove', 'BtnAbReject', 'AbQueue', 'AbResults', 'HistFilter', 'BtnHistReload', 'BtnHistLogs', 'BtnHistPlayLog',
    'BtnHistZip', 'HistGrid', 'MachineText', 'ConsoleX', 'ConsoleS', 'ExePanel', 'ExeBox', 'ExeHint', 'AbModeExes', 'AbExeA', 'AbExeB', 'WorldChk', 'IntroChk', 'WorldHint', 'EnvPanel', 'BtnCopyEnv', 'EnvText', 'StatusText', 'PlayBtn') {
    $ui[$n] = $W.FindName($n)
    if ($null -eq $ui[$n]) { throw "XAML: $n not found" }
}
$ui.MarkBox.Child = New-Xaml $logoMark

# Ícone da janela: a marca rasterizada.
try {
    $iconCanvas = New-Xaml $logoMark
    $iconCanvas.Measure([Windows.Size]::new(320, 320)); $iconCanvas.Arrange([Windows.Rect]::new(0, 0, 320, 320))
    $bmp = [Windows.Media.Imaging.RenderTargetBitmap]::new(64, 64, 19.2, 19.2, [Windows.Media.PixelFormats]::Pbgra32)
    $bmp.Render($iconCanvas)
    $W.Icon = $bmp
} catch { }

# ===================================================================================== estado
$S = @{
    Last = Read-RedlarpLast; Status = Read-Status; Set = $null; Rows = $null; View = $null; Run = $null; RunCtx = $null
    Queue = @(); QueueIndex = 0; Zip = $null; AbFlag = $null; Timer = $null; Smoke = [bool]$SmokeTest; Loading = $true; AbMode = ''
}
if ($Lang) { $S.Last.lang = $Lang }
if ($R.Mode -eq 'simple' -and $S.Last.advanced -eq 'y' -and -not $Mode) { $R.Mode = 'full' }

function Save-Last { Save-RedlarpLast $S.Last }

# ===================================================================================== diálogos
$dialogXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Width="520" SizeToContent="Height" WindowStartupLocation="CenterOwner" ResizeMode="NoResize"
        Background="#1C171D" Foreground="#F7F3F4" FontFamily="Segoe UI" FontSize="13">
  <StackPanel Margin="18">
    <TextBlock x:Name="Msg" TextWrapping="Wrap" Foreground="#F7F3F4" Margin="0,0,0,12"/>
    <StackPanel x:Name="Choices" Margin="0,0,0,10"/>
    <TextBlock x:Name="NoteLabel" Foreground="#A9A1A7" Margin="0,0,0,4"/>
    <TextBox x:Name="Note" Background="#120F12" Foreground="#F7F3F4" BorderBrush="#3D202A" Padding="4,3" Margin="0,0,0,14"/>
    <StackPanel Orientation="Horizontal" HorizontalAlignment="Right">
      <Button x:Name="Ok" MinWidth="90" Padding="12,5" Margin="0,0,8,0" IsDefault="True"/>
      <Button x:Name="Cancel" MinWidth="90" Padding="12,5" IsCancel="True"/>
    </StackPanel>
  </StackPanel>
</Window>
'@

# Pergunta com escolhas (rádio), nota e/ou texto. Devolve @{ Index; Note } ou $null (cancelado).
function Show-Ask([string]$Title, [string]$Text, [string[]]$Choices = @(), [int]$Default = 0, [switch]$Note, [string]$NoteLabel = '', [string]$Value = '') {
    if ($S.Smoke) { return @{ Index = $Default; Note = $Value } }
    $d = New-Xaml $dialogXaml
    $d.Owner = $W; $d.Title = $Title; $d.Icon = $W.Icon
    $d.FindName('Msg').Text = $Text
    $radios = @()
    $panel = $d.FindName('Choices')
    for ($i = 0; $i -lt $Choices.Count; $i++) {
        $rb = [Windows.Controls.RadioButton]::new()
        $rb.Content = $Choices[$i]; $rb.GroupName = 'c'; $rb.Foreground = $W.Foreground; $rb.Margin = '0,3'
        if ($i -eq $Default) { $rb.IsChecked = $true }
        [void]$panel.Children.Add($rb); $radios += $rb
    }
    $noteBox = $d.FindName('Note')
    $d.FindName('NoteLabel').Text = $NoteLabel
    if (-not $Note) { $noteBox.Visibility = 'Collapsed'; $d.FindName('NoteLabel').Visibility = 'Collapsed' }
    $noteBox.Text = $Value
    $d.FindName('Ok').Content = T 'btn.ok'
    $d.FindName('Cancel').Content = T 'btn.cancel'
    $d.FindName('Ok').Add_Click({ $d.DialogResult = $true })
    if ($Note) { $null = $noteBox.Focus() }
    if (-not $d.ShowDialog()) { return $null }
    $idx = 0
    for ($i = 0; $i -lt $radios.Count; $i++) { if ($radios[$i].IsChecked) { $idx = $i } }
    @{ Index = $idx; Note = $noteBox.Text.Trim() }
}

function Show-Info([string]$Text, [string]$Kind = 'Information') {
    if ($S.Smoke) { Write-Host "  [info] $Text"; return }
    [void][Windows.MessageBox]::Show($W, $Text, 'RedLarp', 'OK', $Kind)
}
function Confirm-Ask([string]$Text) {
    if ($S.Smoke) { return $true }
    [Windows.MessageBox]::Show($W, $Text, 'RedLarp', 'YesNo', 'Question') -eq 'Yes'
}

# ===================================================================================== textos
function Set-Texts($root) {
    $stack = [System.Collections.Stack]::new()
    $stack.Push($root)
    while ($stack.Count) {
        $o = $stack.Pop()
        if ($o -is [Windows.FrameworkElement] -and $o.Tag -is [string] -and $o.Tag.StartsWith('t:')) {
            $text = T $o.Tag.Substring(2)
            if ($o -is [Windows.Controls.TextBlock]) { $o.Text = $text }
            elseif ($o -is [Windows.Controls.HeaderedContentControl]) { $o.Header = $text }
            elseif ($o -is [Windows.Controls.Primitives.ToggleButton]) {
                $tb = [Windows.Controls.TextBlock]::new(); $tb.Text = $text; $tb.TextWrapping = 'Wrap'; $o.Content = $tb
            }
            elseif ($o -is [Windows.Controls.ContentControl]) { $o.Content = $text }
        }
        if ($o -is [Windows.DependencyObject]) {
            foreach ($c in [Windows.LogicalTreeHelper]::GetChildren($o)) { if ($c -is [Windows.DependencyObject]) { $stack.Push($c) } }
        }
    }
    $cols = $ui.FlagGrid.Columns
    $cols[1].Header = 'flag'; $cols[2].Header = $(if ($S.Last.groupby -eq 'area') { T 'col.group' } else { T 'col.area' }); $cols[3].Header = T 'col.risk'; $cols[4].Header = T 'col.status'
    $cols[5].Header = T 'col.auto'; $cols[6].Header = T 'col.cache'; $cols[7].Header = T 'col.what'
    $S.Loading2 = $true
    $ui.GroupByBox.ItemsSource = @((T 'flags.groupby.state'), (T 'flags.groupby.area'))
    $ui.GroupByBox.SelectedIndex = $(if ($S.Last.groupby -eq 'area') { 1 } else { 0 })
    $ui.AreaBox.ItemsSource = @(T 'flags.area.all') + @(Get-AreaOrder | ForEach-Object { Get-AreaText $_ })
    $ui.AreaBox.SelectedIndex = [math]::Max(0, [array]::IndexOf(@('') + @(Get-AreaOrder), [string]$S.Last.area))
    $S.Loading2 = $false
    $ui.ModeBtn.Content = if ($R.Mode -eq 'simple') { T 'btn.mode.full' } else { T 'btn.mode.simple' }
    $W.Title = 'RedLarp - ' + (T 'title')
    $m = Get-MachineInfo
    $gone = @(Get-UnsupportedIds | Where-Object { $R.ById[$_].Group -ne 'proibida' })
    $ui.MachineText.Text = (T 'machine' $m.Gpu $m.VramGB $m.Driver $m.Cpu $m.RamGB) + $(if ($gone.Count) { '   ·   ' + (T 'flags.absent' $gone.Count) } else { '' })
}

# ===================================================================================== listas
function Update-ProfileLists {
    $S.Loading = $true
    $items = foreach ($p in $R.Profiles) { [RlItem]@{ Key = $p.Key; Name = "[$($p.Key)] $(Get-ItemName $p)"; About = (Get-ItemAbout $p); Kind = 'profile' } }
    $ui.ProfileList.ItemsSource = @($items)
    $simple = foreach ($p in ($R.Profiles | Where-Object { $_.Simple })) { [RlItem]@{ Key = $p.Key; Name = (Get-ItemName $p); About = (Get-ItemAbout $p); Kind = 'profile' } }
    $ui.SimpleList.ItemsSource = @($simple)
    $names = @(Get-ComboNames)
    $cards = foreach ($n in $names) {
        $set = Read-Combo $n
        $pend = @(Get-PendingOn $set $S.Status)
        [RlItem]@{ Key = $n; Name = $n; About = (T 'combo.card' $set.Count $pend.Count); Kind = 'combo' }
    }
    $ui.ComboCardList.ItemsSource = @($cards)
    $ui.ComboBox.ItemsSource = @($names)
    $ui.AbComboA.ItemsSource = @($names); $ui.AbComboB.ItemsSource = @($names)
    if (-not $S.Last.combo -or $names -notcontains $S.Last.combo) { $S.Last.combo = $names[0] }
    $ui.ComboBox.SelectedItem = $S.Last.combo
    if ($null -eq $ui.AbComboA.SelectedItem) { $ui.AbComboA.SelectedIndex = 0 }
    if ($null -eq $ui.AbComboB.SelectedItem) { $ui.AbComboB.SelectedIndex = [math]::Min(1, $names.Count - 1) }

    # seleção: o último perfil, ou a combinação ativa se o último foi 'C'
    $ui.ProfileList.SelectedItem = $null; $ui.ComboCardList.SelectedItem = $null
    if ($S.Last.profile -eq 'C') { $ui.ComboCardList.SelectedItem = @($cards | Where-Object { $_.Key -eq $S.Last.combo })[0] }
    else { $ui.ProfileList.SelectedItem = @($items | Where-Object { $_.Key -eq $S.Last.profile })[0] }
    if ($null -eq $ui.ProfileList.SelectedItem -and $null -eq $ui.ComboCardList.SelectedItem) { $ui.ProfileList.SelectedIndex = 0 }
    $ui.SimpleList.SelectedItem = @($simple | Where-Object { $_.Key -eq $S.Last.profile })[0]
    if ($null -eq $ui.SimpleList.SelectedItem) { $ui.SimpleList.SelectedIndex = 0 }

    $ui.AbFlagBox.ItemsSource = @($R.Listed | ForEach-Object { "$($_.Id)  -  $(Get-FlagText $_ 'Short')" })
    if ($S.Last.ab) {
        $i = [array]::IndexOf(@($R.Listed | ForEach-Object { $_.Id }), $S.Last.ab)
        if ($i -ge 0) { $ui.AbFlagBox.SelectedIndex = $i }
    }
    if ($ui.AbFlagBox.SelectedIndex -lt 0) { $ui.AbFlagBox.SelectedIndex = 0 }
    $ui.AbSeriesBox.ItemsSource = @($R.Series | ForEach-Object { Get-ItemName $_ })
    $si = [array]::IndexOf(@($R.Series | ForEach-Object { $_.Id }), $S.Last.series)
    $ui.AbSeriesBox.SelectedIndex = [math]::Max(0, $si)

    $runs = @($R.Variants | Where-Object { $_.Runs })
    $auto = Get-AutoVariant
    $S.ExeIds = @('auto') + @($runs | ForEach-Object { $_.Id })
    $ui.ExeBox.ItemsSource = @((T 'exe.auto' $(if ($auto) { T "exe.$($auto.Id)" } else { '-' }))) + @($runs | ForEach-Object { T "exe.$($_.Id)" })
    $ui.ExeBox.SelectedIndex = [math]::Max(0, [array]::IndexOf($S.ExeIds, (Resolve-ExeChoice $S.Last.exe)))
    $names = @($runs | ForEach-Object { T "exe.$($_.Id)" })
    $ui.AbExeA.ItemsSource = $names; $ui.AbExeB.ItemsSource = $names
    $ui.AbExeA.SelectedIndex = 0; $ui.AbExeB.SelectedIndex = [math]::Min(1, $names.Count - 1)
    $ui.AbModeExes.IsEnabled = $runs.Count -ge 2
    Update-ExeHint
    $S.Loading = $false
}

function Update-FlagRows {
    $S.Set = Read-Combo $S.Last.combo
    $auto = Get-AutoIds @($S.Set)
    $rows = [System.Collections.ObjectModel.ObservableCollection[RlFlagRow]]::new()
    $byArea = $S.Last.groupby -eq 'area'
    $areas = @(Get-AreaOrder)
    $groups = @('base', 'nova', 'cpu', 'opt-in', 'diag', 'proibida')
    $n = 0
    foreach ($f in $R.Flags) {
        $n++
        $state = $S.Status[$f.Id].State
        $here = Test-FlagSupported $f
        if (-not $here) { $state = 'ausente' }
        $row = [RlFlagRow]@{
            On = ($S.Set -contains $f.Id -and $here); Enabled = ($f.Group -ne 'proibida' -and $here); Auto = $(if ($auto -contains $f.Id) { T 'col.auto.yes' } else { '' })
            Id = $f.Id; GroupKey = $f.Group; GroupLabel = (Get-GroupText $f.Group); Risk = (Get-RiskText $f.Risk); RiskKey = $f.Risk
            State = $(if ($f.Group -eq 'proibida') { T 'state.proibida' } else { Get-StateText $state }); StateKey = $state
            Short = (Get-FlagText $f 'Short'); Recompile = $(if ($f.Cache) { T 'col.recompiles' } else { '' }); Advanced = [bool]$f.Advanced
            AreaKey = $f.Area; AreaLabel = (Get-AreaText $f.Area)
            Other = $(if ($byArea) { T "group.short.$($f.Group)" } else { Get-AreaText $f.Area })
            Sort = $(if ($byArea) { [array]::IndexOf($areas, $f.Area) * 1000 + [array]::IndexOf($groups, $f.Group) * 100 + $n } else { $n })
        }
        $rows.Add($row)
    }
    $sel = if ($ui.FlagGrid.SelectedItem) { $ui.FlagGrid.SelectedItem.Id } else { $null }
    $S.Rows = $rows
    $view = [Windows.Data.CollectionViewSource]::GetDefaultView($rows)
    $view.SortDescriptions.Add([ComponentModel.SortDescription]::new('Sort', 'Ascending'))
    $view.GroupDescriptions.Add([Windows.Data.PropertyGroupDescription]::new($(if ($byArea) { 'AreaLabel' } else { 'GroupLabel' })))
    $showAdv = [bool]$ui.ShowAdvanced.IsChecked
    $onlyArea = [string]$S.Last.area
    $view.Filter = [Predicate[object]] { param($x) ($showAdv -or -not $x.Advanced -or $x.On) -and (-not $onlyArea -or $x.AreaKey -eq $onlyArea) }.GetNewClosure()
    $S.View = $view
    $ui.FlagGrid.ItemsSource = $view
    if ($sel) { $ui.FlagGrid.SelectedItem = @($rows | Where-Object { $_.Id -eq $sel })[0] }

    $pend = @(Get-PendingOn $S.Set $S.Status)
    if ($pend.Count -gt 1) { $ui.WarnText.Text = T 'warn.manypending' $pend.Count ($pend -join ', '); $ui.WarnBar.Visibility = 'Visible' }
    else { $ui.WarnBar.Visibility = 'Collapsed' }
    $next = Get-NextFlag $S.Set $S.Status
    $ui.BtnNext.Content = if ($next) { T 'btn.next.named' $next.Id } else { T 'btn.next.none' }
    $ui.BtnNext.IsEnabled = [bool]$next
    Update-Detail
    Update-Preview
}

function Get-SelectedFlag { if ($ui.FlagGrid.SelectedItem) { $R.ById[$ui.FlagGrid.SelectedItem.Id] } else { $null } }

function Update-Detail {
    $f = Get-SelectedFlag
    $has = [bool]$f
    foreach ($b in 'BtnDoc', 'BtnAbFlag', 'BtnApprove', 'BtnReject', 'BtnPending') { $ui[$b].IsEnabled = $has -and $f.Group -ne 'proibida' -and (Test-FlagSupported $f) }
    if (-not $f) { $ui.DetTitle.Text = T 'det.none'; $ui.DetMeta.Text = ''; $ui.DetLong.Text = ''; $ui.DetLinks.Text = ''; return }
    $st = $S.Status[$f.Id]
    $ui.DetTitle.Text = $f.Id
    $onTxt = if ($f.On) { $f.On } else { T 'det.default' }
    $offTxt = if ($f.Off) { $f.Off } else { T 'det.default' }
    $ui.DetMeta.Text = "$($f.Var): $(T 'det.on') = $onTxt, $(T 'det.off') = $offTxt`n$(Get-AreaText $f.Area) · $(Get-GroupText $f.Group) · $(T 'col.risk') $(Get-RiskText $f.Risk)$(if ($f.Cache) { ' · ' + (T 'col.recompiles') }) · $(Get-StateText $st.State)$(if ($st.Note) { ': ' + $st.Note })"
    $ui.DetLong.Text = Get-FlagText $f 'Long'
    $links = @()
    if ($f.Requires.Count) { $links += T 'flag.requires' ($f.Requires -join ', ') }
    if ($f.With.Count) { $links += T 'flag.with' ($f.With -join ', ') }
    if ($f.Doc) { $links += "docs\$($f.Doc)" }
    if (-not (Test-FlagSupported $f)) { $links = @(T 'flag.absent' $f.Var (Split-Path -Leaf $R.ExeVarsFor)) + $links }
    $ui.DetLinks.Text = $links -join "`n"
    $ui.BtnDoc.IsEnabled = [bool](Get-DocPath $f.Doc)
}

function Update-History {
    $rows = Read-History
    $filter = $ui.HistFilter.Text.Trim()
    $dt = [System.Data.DataTable]::new()
    $cols = @('Data', 'Perfil', 'Combinacao', 'Serie', 'Testando', 'Resultado', 'MedianoMs', 'P99Ms', 'Travadas100ms', 'Minutos', 'Saida', 'Exe', 'Console', 'Nota', 'Flags')
    foreach ($c in $cols) { [void]$dt.Columns.Add((T "hist.$c")) }
    foreach ($hr in ($rows | Select-Object -Last 500)) {
        $vals = foreach ($c in $cols) { "$($hr.$c)" }
        if ($filter -and -not (($vals -join ' ') -like "*$filter*")) { continue }
        [void]$dt.Rows.Add([object[]]$vals)
    }
    $dt.DefaultView.Sort = (T 'hist.Data') + ' DESC'
    $ui.HistGrid.ItemsSource = $dt.DefaultView
}

# ===================================================================================== o que o Jogar vai rodar
# Devolve @{ Label; Env; Kind ('profile'|'combo'); Key } para o perfil/combinação selecionado.
function Get-PlayTarget {
    if ($R.Mode -eq 'simple') {
        $it = $ui.SimpleList.SelectedItem
        if (-not $it) { return $null }
        $p = $R.Profiles | Where-Object { $_.Key -eq $it.Key } | Select-Object -First 1
        return @{ Label = "[$($p.Key)] $(Get-ItemName $p)"; Env = (Get-ProfileEnv $p); Kind = 'profile'; Key = $p.Key }
    }
    $tab = $ui.Tabs.SelectedItem
    if ($tab -eq $ui.TabCombo -or ($tab -eq $ui.TabProfiles -and $ui.ComboCardList.SelectedItem)) {
        $name = if ($tab -eq $ui.TabCombo) { $S.Last.combo } else { $ui.ComboCardList.SelectedItem.Key }
        $set = Read-Combo $name
        return @{ Label = "[C] $name"; Env = (Get-FlagEnv @($set)); Kind = 'combo'; Key = $name; Set = $set }
    }
    $it = $ui.ProfileList.SelectedItem
    if (-not $it) { return $null }
    $p = $R.Profiles | Where-Object { $_.Key -eq $it.Key } | Select-Object -First 1
    @{ Label = "[$($p.Key)] $(Get-ItemName $p)"; Env = (Get-ProfileEnv $p); Kind = 'profile'; Key = $p.Key }
}

function Format-Env($envMap) {
    if (-not $envMap -or $envMap.Count -eq 0) { return T 'env.none' }
    $lines = @($envMap.Keys | ForEach-Object { "$_=$($envMap[$_])" })
    $text = $lines -join '   '
    if (Test-Recompile $envMap) { $text += "`n" + (T 'warn.recompile') }
    $text
}

function Update-Preview {
    if ($S.Loading) { return }
    $busy = [bool]$S.Run
    $onAb = $R.Mode -eq 'full' -and $ui.Tabs.SelectedItem -eq $ui.TabAB
    $onHist = $R.Mode -eq 'full' -and $ui.Tabs.SelectedItem -eq $ui.TabHistory
    if ($onAb) {
        if ($S.QueueIndex -lt $S.Queue.Count) {
            $q = $S.Queue[$S.QueueIndex]
            $ui.EnvText.Text = "$(T 'ab.nextis' $q.Label)`n$(Format-Env $q.Env)"
        } else { $ui.EnvText.Text = T 'ab.noqueue' }
        $ui.PlayBtn.IsEnabled = $false
    } else {
        $t = Get-PlayTarget
        $ui.EnvText.Text = if ($t) { "$($t.Label)`n$(Format-Env $t.Env)" } else { '' }
        $ui.PlayBtn.IsEnabled = (-not $busy) -and [bool]$t -and -not $onHist -and -not $R.GameError
    }
    $ui.BtnAbNext.IsEnabled = (-not $busy) -and $S.QueueIndex -lt $S.Queue.Count -and -not $R.GameError
    $ui.PlayBtn.Content = if ($busy) { T 'btn.playing' } else { T 'btn.play' }
    if ($R.GameError) { $ui.StatusText.Text = $R.GameError }
}

function Update-ExeHint {
    $v = Get-ExeVariant (Get-ExeChoice)
    $ui.ExeHint.Text = if ($v) { "$($v.File): $(T "exe.$($v.Id).about")" + $(if (-not $v.Measure) { '  ' + (T 'exe.nomeasure') } else { '' }) } else { '' }
    $ui.ExeHint.Foreground = if ($v -and -not $v.Measure) { '#FFD27A' } else { '#A9A1A7' }
}

function Set-Mode {
    $simple = $R.Mode -eq 'simple'
    $ui.SimplePanel.Visibility = if ($simple) { 'Visible' } else { 'Collapsed' }
    $ui.Tabs.Visibility = if ($simple) { 'Collapsed' } else { 'Visible' }
    $ui.EnvPanel.Visibility = if ($simple) { 'Collapsed' } else { 'Visible' }
    $ui.IntroChk.Visibility = if ($simple) { 'Collapsed' } else { 'Visible' }
    $many = @($R.Variants | Where-Object { $_.Runs }).Count -gt 1
    $ui.ExePanel.Visibility = if ($many) { 'Visible' } else { 'Collapsed' }
    $ui.ExeHint.Visibility = $ui.ExePanel.Visibility
    $ui.ModeBtn.Content = if ($simple) { T 'btn.mode.full' } else { T 'btn.mode.simple' }
    Update-Preview
}

# ===================================================================================== partida
function Get-ExeChoice { if ($S.ExeIds -and $ui.ExeBox.SelectedIndex -gt 0) { $S.ExeIds[$ui.ExeBox.SelectedIndex] } else { 'auto' } }
function Get-Console { if ($ui.ConsoleS.IsChecked) { 's' } else { 'x' } }

# Ctx: @{ Kind = 'play'|'ab'; Label; Env; Combo; Series; Testing; QueueItem }
function Start-Play($ctx) {
    if ($S.Run) { return }
    if (Update-RedlarpGame) { Show-Info $R.GameError 'Warning'; Update-Preview; return }
    try {
        $run = Start-LarpGame $ctx.Env $ctx.Label (Get-Console) ([bool]$ui.WorldChk.IsChecked) ([bool]$ui.IntroChk.IsChecked) $(if ($ctx.Exe) { $ctx.Exe } else { Get-ExeChoice }) -DryRun:($DryRun -or $S.Smoke)
    } catch { Show-Info $_.Exception.Message 'Error'; return }
    $S.Run = $run; $S.RunCtx = $ctx
    $S.Last.console = Get-Console; $S.Last.world = $(if ($ui.WorldChk.IsChecked) { 'y' } else { 'n' }); $S.Last.intro = $(if ($ui.IntroChk.IsChecked) { 'y' } else { 'n' })
    $S.Last.exe = Get-ExeChoice; Save-Last
    if ($run.DryRun) { Complete-Play; return }
    $ui.StatusText.Text = T 'status.playing' $ctx.Label
    Update-Preview
    $W.WindowState = 'Minimized'
    $S.Timer = [Windows.Threading.DispatcherTimer]::new()
    $S.Timer.Interval = [TimeSpan]::FromSeconds(1)
    $S.Timer.Add_Tick({ if ($S.Run -and $S.Run.Process.HasExited) { $S.Timer.Stop(); Complete-Play } })
    $S.Timer.Start()
}

function Complete-Play {
    $run = $S.Run; $ctx = $S.RunCtx
    $sum = Complete-LarpGame $run
    $W.WindowState = 'Normal'; $null = $W.Activate()
    $summary = Format-RunSummary $sum
    $result = ''; $note = ''
    if ($R.Mode -eq 'simple') {
        $ui.SimpleSummary.Text = "$($ctx.Label)`n$summary$(if ($sum.Crash) { "`n" + (T 'run.report.gui') })"
    } else {
        $ans = Show-Ask (T 'dlg.result.title') "$($ctx.Label)`n`n$summary" @((T 'res.ok'), (T 'res.problem'), (T 'res.crash')) $(if ($sum.Crash) { 2 } else { 0 }) -Note -NoteLabel (T 'dlg.note')
        if ($ans) { $result = @('ok', 'problema', 'crash')[$ans.Index]; $note = $ans.Note }
    }
    $row = Add-HistoryRow $run $sum $result $note $ctx.Testing $ctx.Combo $ctx.Series
    $S.Run = $null; $S.RunCtx = $null
    $ui.StatusText.Text = ($summary -split "`n")[0]

    if ($ctx.Kind -eq 'ab') {
        $q = $ctx.QueueItem
        $q.Status = if ($result) { T "res.short.$result" } else { T 'res.short.none' }
        $q.Summary = $sum; $q.Result = $result
        $S.QueueIndex++
        Update-Queue
    } elseif ($ctx.Kind -eq 'play' -and $ctx.Combo -and $R.Mode -eq 'full') {
        # Uma única pendente ligada: a partida a testou. Pergunta a decisão.
        $testing = @($ctx.Testing -split ' ' | Where-Object { $_ })
        if ($testing.Count -eq 1 -and $result) {
            $f = $R.ById[$testing[0]]
            Request-Decision $f (T 'dlg.tested' $f.Id) $(if ($result -eq 'ok') { 0 } else { 1 }) $ctx.Combo
        }
    }
    Update-ProfileLists
    if ($R.Mode -eq 'full') { Update-FlagRows; Update-History }
    Update-Preview
}

# Aprovar (0) / reprovar (1) / pendente (2), com nota. Aprovar liga na combinação; reprovar tira.
function Request-Decision($f, [string]$text, [int]$default, [string]$combo) {
    $ans = Show-Ask (T 'dlg.decision.title' $f.Id) $text @((T 'btn.approve'), (T 'btn.reject'), (T 'btn.pending')) $default -Note -NoteLabel (T 'dlg.note') -Value $S.Status[$f.Id].Note
    if (-not $ans -or $ans.Index -eq 2) { return }
    Set-Decision $f $ans.Index $ans.Note $combo
}
function Set-Decision($f, [int]$idx, [string]$note, [string]$combo) {
    $set = Read-Combo $combo
    if ($idx -eq 0) { $S.Status[$f.Id] = @{ State = 'aprovada'; Note = $note }; $null = Set-FlagOn $set $f.Id }
    else { $S.Status[$f.Id] = @{ State = 'reprovada'; Note = $note }; $null = Set-FlagOff $set $f.Id }
    Save-Status $S.Status; Save-Combo $combo $set
    $ui.StatusText.Text = "$($f.Id): $(Get-StateText $S.Status[$f.Id].State)"
}

# ===================================================================================== teste A/B
function New-AbQueue {
    $rounds = [int]$ui.AbRounds.SelectedItem
    $q = @()
    $baseSet = Read-Combo $S.Last.combo
    if ($ui.AbModeFlag.IsChecked) {
        $f = $R.Listed[$ui.AbFlagBox.SelectedIndex]
        $S.AbFlag = $f; $S.AbMode = 'flag'
        $S.Last.ab = $f.Id
        $without = [System.Collections.Generic.List[string]]::new(); foreach ($x in $baseSet) { if ($R.ById[$x].Var -ne $f.Var -and $R.ById[$x].Requires -notcontains $f.Id) { $without.Add($x) } }
        $with = [System.Collections.Generic.List[string]]::new($without); $null = Set-FlagOn $with $f.Id
        $envA = Get-FlagEnv @($without); $envB = Get-FlagEnv @($with)
        for ($i = 1; $i -le $rounds; $i++) {
            $q += @{ Label = "A/B $($f.Id) - A$i ($(T 'ab.without'))"; Side = 'A'; Name = 'A'; Env = $envA; Testing = $f.Id; Series = '' }
            $q += @{ Label = "A/B $($f.Id) - B$i ($(T 'ab.with'))"; Side = 'B'; Name = 'B'; Env = $envB; Testing = $f.Id; Series = '' }
        }
    } elseif ($ui.AbModeSeries.IsChecked) {
        $series = $R.Series[$ui.AbSeriesBox.SelectedIndex]
        $S.AbFlag = $null; $S.AbMode = 'series'; $S.Last.series = $series.Id
        $base = if ($ui.AbBaseBuild.IsChecked) { $R.BuildIds } else { @($baseSet) }
        $runs = Get-SeriesRuns $series $base -AbEnv:([bool]$ui.AbEnvAb.IsChecked)
        if ($ui.AbEnvAb.IsChecked) { $ui.WorldChk.IsChecked = $true }
        for ($i = 1; $i -le $rounds; $i++) {
            foreach ($sr in $runs) {
                $q += @{ Label = "$($series.Id) $($sr.Name) #$i"; Side = $sr.Name; Name = $sr.Name; Env = $sr.Env; Testing = $sr.Name; Series = $series.Id + $(if ($ui.AbEnvAb.IsChecked) { ' (ab-fase2 env)' }) }
            }
        }
    } elseif ($ui.AbModeExes.IsChecked) {
        $runs = @($R.Variants | Where-Object { $_.Runs })
        $va = $runs[$ui.AbExeA.SelectedIndex]; $vb = $runs[$ui.AbExeB.SelectedIndex]
        $S.AbFlag = $null; $S.AbMode = 'exes'
        if (-not $va -or -not $vb -or $va.Id -eq $vb.Id) { Show-Info (T 'ab.exes.same') 'Warning'; return }
        $envC = Get-FlagEnv @($baseSet)
        $test = "$($va.File) x $($vb.File)"
        for ($i = 1; $i -le $rounds; $i++) {
            $q += @{ Label = "A/B $test - A$i ($($va.File))"; Side = 'A'; Name = $va.File; Env = $envC; Testing = $test; Series = ''; Exe = $va.Id }
            $q += @{ Label = "A/B $test - B$i ($($vb.File))"; Side = 'B'; Name = $vb.File; Env = $envC; Testing = $test; Series = ''; Exe = $vb.Id }
        }
    } else {
        $a = [string]$ui.AbComboA.SelectedItem; $b = [string]$ui.AbComboB.SelectedItem
        $S.AbFlag = $null; $S.AbMode = 'combos'
        $envA = Get-FlagEnv @(Read-Combo $a); $envB = Get-FlagEnv @(Read-Combo $b)
        for ($i = 1; $i -le $rounds; $i++) {
            $q += @{ Label = "A/B $a x $b - A$i ($a)"; Side = 'A'; Name = $a; Env = $envA; Testing = "$a x $b"; Series = '' }
            $q += @{ Label = "A/B $a x $b - B$i ($b)"; Side = 'B'; Name = $b; Env = $envB; Testing = "$a x $b"; Series = '' }
        }
    }
    foreach ($item in $q) { $item.Status = T 'res.short.queued'; $item.Summary = $null; $item.Result = '' }
    $used = @($q | ForEach-Object { Get-ExeVariant $(if ($_.Exe) { $_.Exe } else { Get-ExeChoice }) } | Where-Object { $_ -and -not $_.Measure } | ForEach-Object { $_.File } | Select-Object -Unique)
    if ($used.Count -and -not $S.Smoke) { Show-Info (T 'ab.nomeasure' ($used -join ', ')) 'Warning' }
    $S.Queue = $q; $S.QueueIndex = 0
    Save-Last
    Update-Queue
}

function Update-Queue {
    $ui.AbQueue.ItemsSource = @(for ($i = 0; $i -lt $S.Queue.Count; $i++) {
            $q = $S.Queue[$i]
            $mark = if ($i -eq $S.QueueIndex) { '>' } else { ' ' }
            $res = if ($q.Summary -and $null -ne $q.Summary.Median) { "  $($q.Summary.Median) ms / p99 $($q.Summary.P99)" } else { '' }
            "$mark $($q.Label)  -  $($q.Status)$res"
        })
    # resumo por lado/passo, com o veredito contra o primeiro (A ou base)
    $dt = [System.Data.DataTable]::new()
    foreach ($c in 'ab.col.side', 'ab.col.runs', 'ab.col.median', 'ab.col.p99', 'ab.col.hitches', 'ab.col.delta', 'ab.col.verdict', 'ab.col.results') { [void]$dt.Columns.Add((T $c)) }
    $done = @($S.Queue | Where-Object { $_.Summary })
    $names = @($S.Queue | ForEach-Object { $_.Name } | Select-Object -Unique)
    $ref = if ($names.Count) { @($done | Where-Object { $_.Name -eq $names[0] }) } else { @() }
    foreach ($name in $names) {
        $it = @($done | Where-Object { $_.Name -eq $name })
        if (-not $it.Count) { continue }
        $med = Get-Avg ($it | ForEach-Object { $_.Summary.Median })
        $p99 = Get-Avg ($it | ForEach-Object { $_.Summary.P99 })
        $hit = Get-Avg ($it | ForEach-Object { $_.Summary.Hitches })
        $v = Get-AbVerdict ($ref | ForEach-Object { $_.Summary.Median }) ($it | ForEach-Object { $_.Summary.Median }) ($it | ForEach-Object { $_.Result }) -IsRef:($name -eq $names[0])
        $delta = if ($null -ne $v.Delta) { '{0:+0.0;-0.0;0.0} %' -f $v.Delta } else { '' }
        [void]$dt.Rows.Add([object[]]@($name, $it.Count, "$med", "$p99", "$hit", $delta, (T "verdict.$($v.Key)"), (($it | ForEach-Object { if ($_.Result) { T "res.short.$($_.Result)" } else { '-' } }) -join ', ')))
    }
    $ui.AbResults.ItemsSource = $dt.DefaultView
    $finished = $S.Queue.Count -gt 0 -and $S.QueueIndex -ge $S.Queue.Count
    $ui.BtnAbApprove.IsEnabled = $finished -and $S.AbMode -eq 'flag'
    $ui.BtnAbReject.IsEnabled = $finished -and $S.AbMode -eq 'flag'
    if ($finished) { $ui.StatusText.Text = T 'ab.finished' }
    Update-Preview
}

function Start-NextAb {
    if ($S.QueueIndex -ge $S.Queue.Count) { return }
    $q = $S.Queue[$S.QueueIndex]
    $q.Status = T 'res.short.playing'
    Update-Queue
    if (-not $S.Smoke -and -not $DryRun) {
        if (-not (Confirm-Ask (T 'ab.confirm' $q.Label))) { $q.Status = T 'res.short.queued'; Update-Queue; return }
    }
    Start-Play @{ Kind = 'ab'; Label = $q.Label; Env = $q.Env; Combo = $S.Last.combo; Series = $q.Series; Testing = $q.Testing; QueueItem = $q; Exe = $q.Exe }
}

# ===================================================================================== zip-logs
function Invoke-ZipLogs {
    if ($S.Zip) { return }
    $exe = Get-LarpExePath (Get-ExeChoice)
    if (-not (Test-Path $exe)) { Show-Info (T 'err.noexe' $exe) 'Error'; return }
    $psi = [Diagnostics.ProcessStartInfo]::new($exe, 'zip-logs')
    $psi.WorkingDirectory = $R.Here; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
    $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
    $S.Zip = [Diagnostics.Process]::Start($psi)
    $S.ZipOut = $S.Zip.StandardOutput.ReadToEndAsync(); $S.ZipErr = $S.Zip.StandardError.ReadToEndAsync()
    foreach ($b in 'BtnHistZip', 'SimpleReport') { $ui[$b].IsEnabled = $false }
    $ui.StatusText.Text = T 'zip.running'
    $S.ZipTimer = [Windows.Threading.DispatcherTimer]::new()
    $S.ZipTimer.Interval = [TimeSpan]::FromMilliseconds(300)
    $S.ZipTimer.Add_Tick({
            if (-not $S.Zip.HasExited) { return }
            $S.ZipTimer.Stop()
            $out = "$($S.ZipOut.Result)$($S.ZipErr.Result)".Trim()
            $S.Zip = $null
            foreach ($b in 'BtnHistZip', 'SimpleReport') { $ui[$b].IsEnabled = $true }
            $ui.StatusText.Text = ''
            Show-Info ("$out`n`n" + (T 'zip.review'))
            if (-not $S.Smoke) { Start-Process explorer.exe $R.Here }
        })
    $S.ZipTimer.Start()
}

# ===================================================================================== eventos
$ui.LangBox.ItemsSource = @('Português (BR)', 'English')
$ui.LangBox.SelectedIndex = if ($R.Lang -eq 'pt-BR') { 0 } else { 1 }
$ui.AbRounds.ItemsSource = @(1, 2, 3, 4, 5)
$ui.AbRounds.SelectedItem = 2
$ui.ShowAdvanced.IsChecked = $S.Last.advanced -eq 'y'
$ui.ConsoleS.IsChecked = $S.Last.console -eq 's'; $ui.ConsoleX.IsChecked = $S.Last.console -ne 's'
$ui.WorldChk.IsChecked = $S.Last.world -eq 'y'
$ui.IntroChk.IsChecked = $S.Last.intro -eq 'y'

$ui.LangBox.Add_SelectionChanged({
        if ($S.Loading) { return }
        $R.Lang = if ($ui.LangBox.SelectedIndex -eq 0) { 'pt-BR' } else { 'en' }
        $S.Last.lang = $R.Lang; Save-Last
        Set-Texts $W; Update-ProfileLists; Update-FlagRows; Update-History; Update-Queue
    })
$ui.ModeBtn.Add_Click({
        $R.Mode = if ($R.Mode -eq 'simple') { 'full' } else { 'simple' }
        $S.Last.advanced = if ($R.Mode -eq 'full') { 'y' } else { 'n' }; Save-Last
        Set-Mode
    })

$ui.SimpleList.Add_SelectionChanged({ if (-not $S.Loading -and $ui.SimpleList.SelectedItem) { $S.Last.profile = $ui.SimpleList.SelectedItem.Key; Save-Last }; Update-Preview })
$ui.ProfileList.Add_SelectionChanged({
        if ($S.Loading) { return }
        if ($ui.ProfileList.SelectedItem) { $S.Loading = $true; $ui.ComboCardList.SelectedItem = $null; $S.Loading = $false; $S.Last.profile = $ui.ProfileList.SelectedItem.Key; Save-Last }
        Update-Preview
    })
$ui.ComboCardList.Add_SelectionChanged({
        if ($S.Loading) { return }
        if ($ui.ComboCardList.SelectedItem) {
            $S.Loading = $true; $ui.ProfileList.SelectedItem = $null; $S.Loading = $false
            $S.Last.profile = 'C'; $S.Last.combo = $ui.ComboCardList.SelectedItem.Key; Save-Last
            $S.Loading = $true; $ui.ComboBox.SelectedItem = $S.Last.combo; $S.Loading = $false
            Update-FlagRows
        }
        Update-Preview
    })
$ui.ComboCardList.Add_MouseDoubleClick({ if ($ui.ComboCardList.SelectedItem) { $ui.Tabs.SelectedItem = $ui.TabCombo } })
$ui.ProfileList.Add_MouseDoubleClick({ if ($ui.PlayBtn.IsEnabled) { $ui.PlayBtn.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent)) } })
$ui.Tabs.Add_SelectionChanged({ param($sender, $e) if ($e.OriginalSource -eq $ui.Tabs) { if ($ui.Tabs.SelectedItem -eq $ui.TabHistory) { Update-History }; Update-Preview } })

$ui.ComboBox.Add_SelectionChanged({
        if ($S.Loading -or -not $ui.ComboBox.SelectedItem) { return }
        $S.Last.combo = [string]$ui.ComboBox.SelectedItem; Save-Last
        Update-FlagRows
    })
$ui.GroupByBox.Add_SelectionChanged({
        if ($S.Loading -or $S.Loading2 -or $ui.GroupByBox.SelectedIndex -lt 0) { return }
        $S.Last.groupby = $(if ($ui.GroupByBox.SelectedIndex -eq 1) { 'area' } else { 'state' }); Save-Last
        $ui.FlagGrid.Columns[2].Header = $(if ($S.Last.groupby -eq 'area') { T 'col.group' } else { T 'col.area' })
        Update-FlagRows
    })
$ui.AreaBox.Add_SelectionChanged({
        if ($S.Loading -or $S.Loading2 -or $ui.AreaBox.SelectedIndex -lt 0) { return }
        $S.Last.area = $(if ($ui.AreaBox.SelectedIndex -gt 0) { @(Get-AreaOrder)[$ui.AreaBox.SelectedIndex - 1] } else { '' }); Save-Last
        Update-FlagRows
    })
$ui.ShowAdvanced.Add_Click({ $S.Last.advanced = $(if ($ui.ShowAdvanced.IsChecked) { 'y' } else { 'n' }); Save-Last; Update-FlagRows })
$ui.FlagGrid.Add_SelectionChanged({ Update-Detail })

# Clique na caixa de uma flag: liga/desliga na combinação ativa.
$ui.FlagGrid.AddHandler([Windows.Controls.Primitives.ButtonBase]::ClickEvent, [Windows.RoutedEventHandler] {
        param($sender, $e)
        $cb = $e.OriginalSource
        if ($cb -isnot [Windows.Controls.CheckBox]) { return }
        $row = $cb.DataContext
        if (-not $row -or -not $row.Enabled) { return }
        Switch-Flag $row.Id ([bool]$cb.IsChecked)
    })
function Switch-Flag([string]$id, [bool]$on) {
    $set = Read-Combo $S.Last.combo
    if ($on) {
        $added = @(Set-FlagOn $set $id)
        if ($added.Count) { $ui.StatusText.Text = T 'flag.addedreq' $id ($added -join ', ') }
    } else {
        $removed = @(Set-FlagOff $set $id)
        if ($removed.Count) { $ui.StatusText.Text = T 'flag.removeddep' $id ($removed -join ', ') }
    }
    Save-Combo $S.Last.combo $set
    Update-FlagRows
}

$ui.BtnNext.Add_Click({ $next = Get-NextFlag (Read-Combo $S.Last.combo) $S.Status; if ($next) { Switch-Flag $next.Id $true } })
$ui.BtnStable.Add_Click({
        if (-not (Confirm-Ask (T 'combo.confirmstable' $S.Last.combo))) { return }
        Save-Combo $S.Last.combo ([System.Collections.Generic.List[string]]::new([string[]]$R.StableIds)); Update-FlagRows
    })

function Read-ComboNameDialog([string]$title, [string]$value) {
    while ($true) {
        $ans = Show-Ask $title (T 'combo.askname') @() 0 -Note -NoteLabel (T 'combo.name') -Value $value
        if (-not $ans) { return $null }
        $n = $ans.Note
        if (-not (Test-ComboName $n)) { Show-Info (T 'combo.badname') 'Warning'; $value = $n; continue }
        if ((Get-ComboNames) -contains $n) { Show-Info (T 'combo.exists' $n) 'Warning'; $value = $n; continue }
        return $n
    }
}
$ui.BtnComboNew.Add_Click({
        $n = Read-ComboNameDialog (T 'btn.combo.new') ''
        if (-not $n) { return }
        Save-Combo $n ([System.Collections.Generic.List[string]]::new([string[]]$R.StableIds))
        $S.Last.combo = $n; Save-Last; Update-ProfileLists; Update-FlagRows
    })
$ui.BtnComboSaveAs.Add_Click({
        $n = Read-ComboNameDialog (T 'btn.combo.saveas') "$($S.Last.combo) 2"
        if (-not $n) { return }
        Save-Combo $n (Read-Combo $S.Last.combo)
        $S.Last.combo = $n; Save-Last; Update-ProfileLists; Update-FlagRows
        $ui.StatusText.Text = T 'combo.saved' $n
    })
$ui.BtnComboRename.Add_Click({
        $n = Read-ComboNameDialog (T 'btn.combo.rename') $S.Last.combo
        if (-not $n) { return }
        Rename-Combo $S.Last.combo $n
        $S.Last.combo = $n; Save-Last; Update-ProfileLists; Update-FlagRows
    })
$ui.BtnComboDelete.Add_Click({
        if (@(Get-ComboNames).Count -le 1) { Show-Info (T 'combo.lastone') 'Warning'; return }
        if (-not (Confirm-Ask (T 'combo.confirmdelete' $S.Last.combo))) { return }
        Remove-Combo $S.Last.combo
        $S.Last.combo = @(Get-ComboNames)[0]; Save-Last; Update-ProfileLists; Update-FlagRows
    })
$ui.BtnComboImport.Add_Click({
        $dlg = [Microsoft.Win32.OpenFileDialog]::new()
        $dlg.Filter = 'RedLarp (*.txt)|*.txt'; $dlg.InitialDirectory = $R.Logs
        if (-not $dlg.ShowDialog($W)) { return }
        $base = [IO.Path]::GetFileNameWithoutExtension($dlg.FileName) -replace '^redlarp-combo-', '' -replace '[^\p{L}\p{N} _.\-]', '_'
        $n = Read-ComboNameDialog (T 'btn.combo.import') $base.Substring(0, [math]::Min(40, $base.Length))
        if (-not $n) { return }
        $set = Import-Combo $dlg.FileName $n
        $S.Last.combo = $n; Save-Last; Update-ProfileLists; Update-FlagRows
        $ui.StatusText.Text = T 'combo.imported' $n $set.Count
    })
$ui.BtnComboExport.Add_Click({
        $file = Export-Combo $S.Last.combo (Read-Combo $S.Last.combo) $S.Status (Split-Path -Leaf (Get-LarpExePath (Get-ExeChoice))) (Get-Console)
        Show-Info (T 'combo.exported' $file)
        if (-not $S.Smoke) { Start-Process explorer.exe "/select,`"$file`"" }
    })

$ui.BtnDoc.Add_Click({ $f = Get-SelectedFlag; $p = if ($f) { Get-DocPath $f.Doc }; if ($p) { Start-Process $p } })
$ui.BtnAbFlag.Add_Click({
        $f = Get-SelectedFlag
        if (-not $f) { return }
        $ui.AbModeFlag.IsChecked = $true
        $ui.AbFlagBox.SelectedIndex = [array]::IndexOf(@($R.Listed | ForEach-Object { $_.Id }), $f.Id)
        $ui.Tabs.SelectedItem = $ui.TabAB
        New-AbQueue
    })
$ui.BtnApprove.Add_Click({ $f = Get-SelectedFlag; if ($f) { Request-Decision $f (Get-FlagText $f 'Short') 0 $S.Last.combo; Update-FlagRows; Update-ProfileLists } })
$ui.BtnReject.Add_Click({ $f = Get-SelectedFlag; if ($f) { Request-Decision $f (Get-FlagText $f 'Short') 1 $S.Last.combo; Update-FlagRows; Update-ProfileLists } })
$ui.BtnPending.Add_Click({
        $f = Get-SelectedFlag
        if (-not $f) { return }
        $S.Status[$f.Id] = @{ State = $(if ($f.Group -in 'base', 'diag') { $f.Group } else { 'pendente' }); Note = '' }
        Save-Status $S.Status; Update-FlagRows
    })

$ui.BtnAbBuild.Add_Click({ New-AbQueue })
$ui.BtnAbNext.Add_Click({ Start-NextAb })
$ui.BtnAbApprove.Add_Click({ if ($S.AbFlag) { Request-Decision $S.AbFlag (T 'ab.decide' $S.AbFlag.Id) 0 $S.Last.combo; Update-FlagRows } })
$ui.BtnAbReject.Add_Click({ if ($S.AbFlag) { Request-Decision $S.AbFlag (T 'ab.decide' $S.AbFlag.Id) 1 $S.Last.combo; Update-FlagRows } })
foreach ($c in 'AbModeFlag', 'AbModeSeries', 'AbModeCombos', 'AbModeExes') { $ui[$c].Add_Checked({ $S.Queue = @(); $S.QueueIndex = 0; if (-not $S.Loading) { Update-Queue } }) }

$ui.HistFilter.Add_TextChanged({ Update-History })
$ui.BtnHistReload.Add_Click({ Update-History })
$ui.BtnHistLogs.Add_Click({ Start-Process explorer.exe $R.Logs })
$ui.SimpleLogs.Add_Click({ Start-Process explorer.exe $R.Logs })
$ui.BtnHistPlayLog.Add_Click({ $p = Join-Path $R.Logs 'play.log'; if (Test-Path $p) { Start-Process notepad.exe $p } })
$ui.BtnHistZip.Add_Click({ Invoke-ZipLogs })
$ui.SimpleReport.Add_Click({ Invoke-ZipLogs })
$ui.BtnCopyEnv.Add_Click({ [Windows.Clipboard]::SetText($ui.EnvText.Text) })
foreach ($c in 'ConsoleX', 'ConsoleS', 'WorldChk', 'IntroChk') { $ui[$c].Add_Click({ Update-Preview }) }
$ui.ExeBox.Add_SelectionChanged({ if ($S.Loading) { return }; Update-ExeVars (Get-LarpExePath (Get-ExeChoice)); Update-ExeHint; Update-FlagRows })

function Invoke-PlaySelected {
    $t = Get-PlayTarget
    if (-not $t) { return }
    $ctx = @{ Kind = 'play'; Label = $t.Label; Env = $t.Env; Combo = ''; Series = ''; Testing = '' }
    if ($t.Kind -eq 'combo') {
        $ctx.Combo = $t.Key
        $S.Last.profile = 'C'; $S.Last.combo = $t.Key
        $pend = @(Get-PendingOn $t.Set $S.Status)
        $ctx.Testing = $pend -join ' '
        if ($pend.Count -gt 1 -and -not (Confirm-Ask (T 'warn.manypending.ask' $pend.Count ($pend -join ', ')))) { return }
    } else { $S.Last.profile = $t.Key }
    Save-Last
    Start-Play $ctx
}
$ui.PlayBtn.Add_Click({ Invoke-PlaySelected })

$W.Add_Closing({ param($sender, $e)
        if ($S.Run -and -not $S.Run.Process.HasExited) {
            if (-not (Confirm-Ask (T 'close.running'))) { $e.Cancel = $true }
        }
    })

# ===================================================================================== início
Set-Texts $W
Update-ProfileLists
Update-FlagRows
Set-Mode
$S.Loading = $false
Update-Queue
Update-Preview
if ($R.GameError) { $ui.StatusText.Text = $R.GameError }

if ($SmokeTest) {
    # Percorre o que a janela faz, sem mostrar nada: perfis, combinações, séries e idioma, em dry run.
    $ok = $true
    try {
        foreach ($i in 0..($ui.ProfileList.Items.Count - 1)) { $ui.ProfileList.SelectedIndex = $i; Invoke-PlaySelected }
        $ui.Tabs.SelectedItem = $ui.TabCombo
        Invoke-PlaySelected
        Save-Combo 'smoke-a' ([System.Collections.Generic.List[string]]::new([string[]]$R.StableIds)); $S.Last.combo = 'smoke-a'; Update-ProfileLists; Update-FlagRows
        $ui.GroupByBox.SelectedIndex = 1; $ui.AreaBox.SelectedIndex = 1
        if (@($S.View).Count -lt 5 -or @($S.View | Where-Object { $_.AreaKey -ne 'cpu' }).Count) { throw 'area filter' }
        $ui.AreaBox.SelectedIndex = 0; $ui.GroupByBox.SelectedIndex = 0
        Switch-Flag 'record-highest' $true
        $set = Read-Combo 'smoke-a'
        if (-not ($set -contains 'join-wake')) { throw 'record-highest did not turn join-wake on' }
        $envMap = Get-FlagEnv @($set)
        if ($envMap['LARP_CPU_REPORT'] -ne '1') { throw 'cpu-report not automatic' }
        Switch-Flag 'join-wake' $false
        if ((Read-Combo 'smoke-a') -contains 'record-highest') { throw 'record-highest stayed without join-wake' }
        Rename-Combo 'smoke-a' 'smoke-b'; $S.Last.combo = 'smoke-b'; Update-ProfileLists; Update-FlagRows
        $ui.Tabs.SelectedItem = $ui.TabAB
        $ui.AbModeSeries.IsChecked = $true; $ui.AbSeriesBox.SelectedIndex = 0; $ui.AbRounds.SelectedItem = 1; $ui.AbBaseBuild.IsChecked = $true
        New-AbQueue
        while ($S.QueueIndex -lt $S.Queue.Count) { Start-NextAb }
        $ui.AbModeFlag.IsChecked = $true; $ui.AbFlagBox.SelectedIndex = 0; $ui.AbRounds.SelectedItem = 1
        New-AbQueue
        while ($S.QueueIndex -lt $S.Queue.Count) { Start-NextAb }
        $ui.AbModeCombos.IsChecked = $true; New-AbQueue
        while ($S.QueueIndex -lt $S.Queue.Count) { Start-NextAb }
        if ($ui.AbModeExes.IsEnabled) {
            $ui.AbModeExes.IsChecked = $true; $ui.AbExeA.SelectedIndex = 0; $ui.AbExeB.SelectedIndex = 1; New-AbQueue
            while ($S.QueueIndex -lt $S.Queue.Count) { Start-NextAb }
            if (@($S.Queue | Where-Object { $_.Exe }).Count -ne $S.Queue.Count) { throw 'exe A/B queue without Exe' }
        }
        $ui.LangBox.SelectedIndex = 1; $ui.LangBox.SelectedIndex = 0
        $R.Mode = 'simple'; Set-Mode; Invoke-PlaySelected
        Remove-Combo 'smoke-b'
        Write-Host "SMOKE OK: $($ui.HistGrid.Items.Count) history rows, queue $($S.Queue.Count)"
    } catch { $ok = $false; Write-Host "SMOKE FAIL: $($_.Exception.Message) at $($_.InvocationInfo.ScriptLineNumber)" }
    if (-not $ok) { exit 1 }
    exit 0
}

if ($Tab) { $ui.Tabs.SelectedItem = @{ profiles = $ui.TabProfiles; combo = $ui.TabCombo; ab = $ui.TabAB; history = $ui.TabHistory }[$Tab] }
if ($Screenshot) {
    # Grava a janela num PNG e fecha (para documentação e revisão do layout).
    $W.Add_ContentRendered({
            $W.Dispatcher.InvokeAsync({
                    $bmp = [Windows.Media.Imaging.RenderTargetBitmap]::new([int]$W.ActualWidth, [int]$W.ActualHeight, 96, 96, [Windows.Media.PixelFormats]::Pbgra32)
                    $bmp.Render($W)
                    $enc = [Windows.Media.Imaging.PngBitmapEncoder]::new()
                    $enc.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($bmp))
                    $fs = [IO.File]::Create($Screenshot); $enc.Save($fs); $fs.Close()
                    $W.Close()
                }, [Windows.Threading.DispatcherPriority]::ApplicationIdle) | Out-Null
        })
}
[void]$W.ShowDialog()
