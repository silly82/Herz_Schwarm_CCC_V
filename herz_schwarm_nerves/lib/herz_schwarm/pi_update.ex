defmodule HerzSchwarm.PiUpdate do
  @moduledoc "Systemd übernimmt Download, Build und Neustart unabhängig vom Webprozess."
  @dir "~/.local/share/herz-schwarm/updates"

  def allowed?(address) do
    ip = address |> :inet.ntoa() |> to_string()

    ip in ["127.0.0.1", "::1"] or
      ip in String.split(System.get_env("HERZ_UPDATE_CLIENTS", ""), ",")
  end

  def status do
    with {:ok, raw} <- File.read(Path.expand(@dir <> "/status.json")),
         {:ok, status} <- Jason.decode(raw) do
      status
    else
      _ -> %{}
    end
  end

  def available?(%{"item" => %{"version" => version}}, current) do
    case Version.parse(version) do
      {:ok, parsed} -> Version.compare(parsed, current) == :gt
      :error -> false
    end
  end

  def available?(_, _), do: false

  def request(_, _, false), do: "Nur vom freigegebenen Rechner möglich."

  def request(action, shown, true) when action in ["check", "install"] do
    fresh = status()
    current = to_string(Application.spec(:herz_schwarm, :vsn))

    cond do
      fresh["busy"] ->
        "Update läuft bereits."

      action == "check" ->
        start("check")

      not available?(fresh, current) or fresh["item"] != shown["item"] ->
        "Release geändert. Bitte erneut prüfen."

      HerzSchwarm.OtaBatch.status().active -> "Bitte das Badge-Update abwarten."
      HerzSchwarm.BridgeUpdater.state().state == :running ->
        "Bitte das Bridge-Update abwarten."

      true ->
        case File.write(Path.expand(@dir <> "/request.json"), Jason.encode!(fresh["item"])) do
          :ok -> start("install")
          _ -> "Update-Auftrag konnte nicht gespeichert werden."
        end
    end
  end

  defp start(action) do
    case System.cmd(
           "sudo",
           ["-n", "systemctl", "start", "--no-block", "herz-update@#{action}.service"],
           stderr_to_stdout: true
         ) do
      {_, 0} -> "Auftrag gestartet."
      _ -> "Update-Dienst nicht verfügbar."
    end
  rescue
    ErlangError -> "Update-Dienst nicht verfügbar."
  end
end
