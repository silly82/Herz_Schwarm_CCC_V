defmodule HerzSchwarmWeb.BadgeUpdateLive do
  @moduledoc """
  Funk-Update der Badges: Firmware ablegen und den Update-Ausloeser senden
  (siehe `HerzSchwarm.BadgeOta`).
  """

  use HerzSchwarmWeb, :live_view

  alias HerzSchwarm.{BadgeOta, Bridge, PeerTracker, OtaBatch, PiUpdate, FirmwareCheck}

  @max_file_size 2 * 1024 * 1024
  @default_port 4000

  @impl true
  def mount(_params, _session, socket) do
    if connected?(socket) do
      Phoenix.PubSub.subscribe(HerzSchwarm.PubSub, "peers:count")
    end

    managed = OtaBatch.managed?()

    if connected?(socket), do: Process.send_after(self(), :batch, 1500)

    admin =
      if connected?(socket) and managed do
        case get_connect_info(socket, :peer_data) do
          %{address: addr} -> PiUpdate.allowed?(addr)
          _ -> false
        end
      else
        not managed
      end

    peers = PeerTracker.get_status()

    socket =
      socket
      |> assign(
        bridge_connected: Bridge.connected?(),
        peers: peers.peers,
        snapshot_ms: peers.snapshot_ms,
        managed: managed,
        admin: admin,
        batch: OtaBatch.status(),
        info: BadgeOta.info(),
        key_configured: BadgeOta.key_configured?(),
        ip: default_ip(),
        port: Integer.to_string(default_port()),
        store_error: nil,
        trigger_msg: nil,
        trigger_error: nil
      )
      |> allow_upload(:firmware,
        accept: ~w(.bin),
        max_entries: 1,
        max_file_size: @max_file_size
      )

    {:ok, socket}
  end

  @impl true
  def render(assigns) do
    assigns =
      assign(
        assigns,
        :target,
        if(assigns.info, do: BadgeOta.format_version(assigns.info.version))
      )

    target = assigns.info && assigns.info.version

    rows =
      for p <- FirmwareCheck.rows(assigns) do
        Map.put(p, :stand, FirmwareCheck.classify(p, target))
      end

    counts = Enum.frequencies_by(rows, & &1.stand)

    assigns =
      assign(assigns,
        rows: rows,
        counts: counts,
        candidates: Map.get(counts, :older, 0),
        verified: MapSet.new(assigns.batch.confirmed),
        open_macs: MapSet.new(assigns.batch.missing)
      )

    ~H"""
    <div class="max-w-4xl mx-auto px-4 py-6">
      <header class="flex items-center justify-between mb-6">
        <h1 class="text-2xl font-bold text-pink-400">&#x1F4E1; Badge-Update per Funk</h1>

        <div class="flex items-center gap-3">
          <span class={"badge #{if @bridge_connected, do: "badge-ok", else: "badge-err"}"}>
            Bridge: {if @bridge_connected, do: "verbunden", else: "getrennt"}
          </span>
          <.link navigate={~p"/"} class="badge badge-info">&larr; Dashboard</.link>
        </div>
      </header>

      <div class="card mb-6 border border-yellow-700">
        <h2 class="text-yellow-400">&#x26A0;&#xFE0F; Voraussetzungen</h2>

        <ul class="list-disc pl-5 text-sm text-gray-300">
          <li :if={@managed}>
            Ab Badge 1.12.0 einmalig den privaten OTA-Build per USB flashen.
            Der öffentliche Web-Flasher enthält kein OTA. Nur direkt von der Bridge erkannte Badges werden berücksichtigt.
          </li>

          <li :if={!@managed}>
            Badges ab Firmware 1.7.0, einmalig per USB geflasht und mit <code>ota_secret.h</code>
            gebaut (WLAN-Zugang und Schlüssel). Die Update-Datei muss ein OTA-Release mit Gerätekennung sein (ab 1.9.0).
          </li>

          <li :if={!@managed}>
            Dieser Rechner ist im WLAN der Badges erreichbar; die Adresse unten ist seine Adresse dort.
          </li>

          <li>
            Nur Badges mit <strong>älterer</strong>
            Version aktualisieren sich. Sie verlassen dafür kurz den Schwarm und starten danach neu.
          </li>
        </ul>

        <p :if={!@key_configured} id="key-missing" class="text-sm text-red-400 mt-2">
          Kein Schlüssel gesetzt: Umgebungsvariable <code>BADGE_OTA_KEY</code>
          mit demselben Text wie <code>OTA_KEY</code>
          in <code>ota_secret.h</code>
          setzen und die App neu starten.
        </p>
      </div>

      <div class="card mb-6">
        <h2>&#x1F4E4; Badge-Firmware ablegen</h2>

        <p :if={!@admin}>Bedienung nur am freigegebenen Rechner.</p>

        <form
          :if={@admin && !@batch.active}
          id="badge-fw-form"
          phx-change="validate"
          phx-submit="store"
        >
          <.live_file_input upload={@uploads.firmware} class="text-sm text-gray-300 mb-3" />
          <div :for={entry <- @uploads.firmware.entries} class="text-sm text-gray-400 mb-2">
            <span class="font-mono">{entry.client_name}</span>
            ({format_bytes(entry.client_size)}) &middot; Upload {entry.progress}&nbsp;%
            <button
              type="button"
              class="text-pink-400 ml-2"
              phx-click="cancel-upload"
              phx-value-ref={entry.ref}
            >
              &times;
            </button>

            <p :for={err <- upload_errors(@uploads.firmware, entry)} class="text-red-400">
              {upload_error_text(err)}
            </p>
          </div>

          <p :for={err <- upload_errors(@uploads.firmware)} class="text-red-400 text-sm mb-2">
            {upload_error_text(err)}
          </p>

          <button type="submit" class="btn btn-go w-full" disabled={!upload_ready?(assigns)}>
            &#x1F4BE; Ablegen
          </button>
        </form>

        <p :if={@store_error} id="store-error" class="text-sm text-red-400 mt-3">{@store_error}</p>

        <dl :if={@info} id="badge-fw-info" class="grid grid-cols-2 gap-2 text-sm mt-4">
          <dt class="text-gray-400">Abgelegte Version</dt>

          <dd id="badge-fw-version" class="font-mono">{@target}</dd>

          <dt class="text-gray-400">Image-Profil</dt>
          <dd>
            OTA · {if Map.get(@info, :ble), do: "BLE-Profil 1 erkannt", else: "BLE nicht erkannt"}
          </dd>
          <dt class="text-gray-400">Größe</dt>

          <dd class="font-mono">{format_bytes(@info.size)}</dd>

          <dt class="text-gray-400">MD5</dt>

          <dd class="font-mono break-all">{Base.encode16(@info.md5, case: :lower)}</dd>
        </dl>

        <p :if={!@info} id="badge-fw-none" class="text-sm text-gray-400 mt-3">
          Noch keine Badge-Firmware abgelegt.
        </p>
      </div>

      <div class="card mb-6">
        <h2>&#x1F680; Update auslösen</h2>

        <div :if={@managed} id="ota-hotspot">
          <h3 class="font-bold mt-3">Herz-Schwarm-OTA · 2,4 GHz · Kanal 1</h3>

          <p class="text-sm text-gray-400 mb-3">
            Temporäres WLAN ohne Internet. Maximal zehn Badges pro Gruppe.
            Automatischer Stopp nach Abschluss oder spätestens nach zehn Minuten.
          </p>

          <p :if={@batch.target} class="text-sm">
            Auftrag für {@batch.target} · {length(@batch.downloaded)} geprüfte Download-Anfragen
          </p>
          <p role="status">{@batch.message} · {@batch.done} von {@batch.total} bestätigt</p>

          <p :if={@batch.missing != []} class="text-sm break-all">
            Offen: {Enum.join(@batch.missing, ", ")}
          </p>

          <button
            :if={@admin && !@batch.active}
            class="btn btn-go w-full"
            phx-click="batch-start"
            phx-value-image={@info && Base.encode16(@info.md5)}
            phx-value-scope="pilot"
            disabled={!can_trigger?(assigns) || @candidates == 0}
            data-confirm="Nur die zwei geeigneten Badges mit dem stärksten Signal aktualisieren?"
          >
            Testlauf · maximal 2 Badges
          </button>
          <button
            :if={@admin && !@batch.active}
            class="btn btn-go w-full mt-3"
            phx-click="batch-start"
            phx-value-image={@info && Base.encode16(@info.md5)}
            phx-value-scope="all"
            disabled={!can_trigger?(assigns) || @candidates == 0}
            data-confirm="Update-WLAN starten und ältere OTA-Badges gruppenweise aktualisieren?"
          >
            Alle veralteten Kandidaten aktualisieren ({@candidates})
          </button>

          <button
            :if={@admin && @batch.active}
            class="btn btn-stop w-full"
            phx-click="batch-stop"
            data-confirm="WLAN abschalten? Laufende Downloads werden unterbrochen."
          >Abbrechen und WLAN abschalten</button>
        </div>

        <form :if={!@managed} id="badge-ota-form" phx-change="target" phx-submit="trigger">
          <div class="grid grid-cols-1 sm:grid-cols-2 gap-3 mb-3">
            <label class="text-sm text-gray-400">
              Adresse dieses Rechners im Badge-WLAN
              <input
                id="ota-ip"
                type="text"
                name="ip"
                value={@ip}
                placeholder="192.168.4.1"
                class="block w-full mt-1 px-2 py-1 rounded bg-gray-900 border border-gray-700 font-mono text-gray-100"
              />
            </label>

            <label class="text-sm text-gray-400">
              Port
              <input
                id="ota-port"
                type="number"
                name="port"
                min="1"
                max="65535"
                value={@port}
                class="block w-full mt-1 px-2 py-1 rounded bg-gray-900 border border-gray-700 font-mono text-gray-100"
              />
            </label>
          </div>

          <button type="submit" class="btn btn-go w-full" disabled={!can_trigger?(assigns)}>
            &#x25B6; Update an alle Badges senden
          </button>
        </form>

        <p :if={@trigger_msg} id="trigger-msg" class="text-sm text-gray-300 mt-3">{@trigger_msg}</p>

        <p :if={@trigger_error} id="trigger-error" class="text-sm text-red-400 mt-3">
          {@trigger_error}
        </p>
      </div>

      <div id="firmware-check" class="card overflow-x-auto">
        <h2>Firmwarekontrolle · Soll {@target || "noch nicht festgelegt"}</h2>
        <p class="text-sm text-gray-400 my-2">
          Ziel ist das abgelegte Image. Die Bridge meldet Version und Empfangsalter.
          BLE und OTA sind optionale Build-Funktionen. Gleiche Versionen können unterschiedlich ausgestattet sein.
        </p>
        <p :if={@rows == []} class="text-sm text-gray-400">
          Keine Badges in Funkreichweite der Bridge.
        </p>
        <div class="flex flex-wrap gap-2 my-3" id="firmware-counts">
          <span
            :for={key <- [:current, :older, :newer, :legacy, :stale, :unknown, :no_target]}
            :if={Map.has_key?(@counts, key)}
            class={"badge " <> tone(key)}
          >
            {FirmwareCheck.label(key)} · {@counts[key]}
          </span>
        </div>
        <table :if={@rows != []} class="w-full text-sm">
          <thead>
            <tr class="text-left text-gray-400">
              <th>MAC</th><th>Ist</th><th>Stand</th><th>Funktionen laut Version</th><th>OTA</th>
            </tr>
          </thead>
          <tbody>
            <tr :for={p <- @rows} class="border-t border-gray-800">
              <td class="py-2 font-mono whitespace-nowrap">{p.mac}</td>
              <td class="font-mono">{p.fw || "–"}</td>
              <td><span class={"badge " <> tone(p.stand)}>{FirmwareCheck.label(p.stand)}</span></td>
              <td>{FirmwareCheck.capabilities(p.fw)}</td>
              <td>
                <span :if={MapSet.member?(@verified, p.mac)} class="text-green-400">✓ {@batch.target} bestätigt</span>
                <span :if={MapSet.member?(@open_macs, p.mac)}>{@batch.target} offen</span>
                <button
                  :if={@managed && @admin && !@batch.active && p.stand == :older}
                  class="btn btn-go"
                  phx-click="batch-start"
                  phx-value-image={@info && Base.encode16(@info.md5)}
                  phx-value-scope="one"
                  phx-value-mac={p.mac}
                  disabled={!can_trigger?(assigns)}
                  data-confirm={"Nur #{p.mac} auf #{@target} aktualisieren?"}
                >
                  Aktualisieren
                </button>
              </td>
            </tr>
          </tbody>
        </table>
        <p class="text-sm text-gray-400 mt-3">
          Gruppen-OTA ab 1.12.0 mit privatem OTA-Build und höchstens 15 Sekunden Empfangsalter.
          Nur im Pi-Hotspot-Modus sind einzelne MACs adressierbar. Ein Haken bestätigt die Version nach einer autorisierten Download-Anfrage.
        </p>
      </div>
    </div>
    """
  end

  # --- Events ---

  @impl true
  def handle_event(action, _, %{assigns: %{admin: false}} = socket)
      when action in ["batch-start", "batch-stop", "trigger", "store"],
      do: {:noreply, socket}

  def handle_event("trigger", _, %{assigns: %{managed: true}} = socket), do: {:noreply, socket}

  def handle_event(
        "batch-start",
        params,
        %{assigns: %{managed: true, info: %{md5: md5} = info}} = socket
      ) do
    scope =
      case params do
        %{"scope" => "one", "mac" => mac} when is_binary(mac) -> {:one, mac}
        %{"scope" => "pilot"} -> :pilot
        %{"scope" => "all"} -> :all
        _ -> nil
      end

    msg =
      if scope && params["image"] == Base.encode16(md5) do
        OtaBatch.start(info, scope)
      else
        "Ziel oder Firmware geändert. Bitte erneut prüfen."
      end

    {:noreply, assign(socket, batch: OtaBatch.status(), trigger_error: msg)}
  end

  def handle_event("batch-start", _, socket), do: {:noreply, socket}

  def handle_event("batch-stop", _, socket) do
    OtaBatch.cancel()
    {:noreply, assign(socket, batch: OtaBatch.status())}
  end

  def handle_event("validate", _params, socket), do: {:noreply, socket}

  def handle_event("cancel-upload", %{"ref" => ref}, socket) do
    {:noreply, cancel_upload(socket, :firmware, ref)}
  end

  def handle_event("store", _params, socket) do
    results =
      consume_uploaded_entries(socket, :firmware, fn %{path: path}, _entry ->
        # store_image liest die Datei synchron; der Upload-Tempfile wird erst danach geloescht
        result =
          if OtaBatch.status().active do
            {:error, :busy}
          else
            if OtaBatch.managed?() and not OtaBatch.compatible?(File.read!(path), BadgeOta.key()) do
              {:error, :profile}
            else
              BadgeOta.store_image(path)
            end
          end

        {:ok, result}
      end)

    case results do
      [{:ok, info}] ->
        {:noreply, assign(socket, info: info, store_error: nil, trigger_msg: nil)}

      [{:error, reason}] ->
        {:noreply, assign(socket, store_error: store_error_text(reason))}

      [] ->
        {:noreply, assign(socket, store_error: "Bitte zuerst eine .bin-Datei auswählen.")}
    end
  end

  def handle_event("target", params, socket) do
    {:noreply,
     assign(socket,
       ip: Map.get(params, "ip", socket.assigns.ip),
       port: Map.get(params, "port", socket.assigns.port)
     )}
  end

  def handle_event("trigger", params, socket) do
    ip_str = Map.get(params, "ip", socket.assigns.ip)
    port_str = Map.get(params, "port", socket.assigns.port)
    socket = assign(socket, ip: ip_str, port: port_str)

    with {:ok, ip} <- parse_ip(ip_str),
         {:ok, port} <- parse_port(port_str),
         {:ok, _id} <- BadgeOta.trigger(ip, port) do
      msg =
        "Auslöser gesendet. Badges mit älterer Firmware laden jetzt von " <>
          "http://#{BadgeOta.format_ip(ip)}:#{port}/firmware/badge.bin und starten danach neu."

      {:noreply, assign(socket, trigger_msg: msg, trigger_error: nil)}
    else
      {:error, reason} ->
        {:noreply, assign(socket, trigger_msg: nil, trigger_error: trigger_error_text(reason))}
    end
  end

  # --- PubSub ---

  @impl true
  def handle_info({:peers, status}, socket) do
    {:noreply,
     assign(socket,
       bridge_connected: status.bridge_connected,
       peers: status.peers,
       snapshot_ms: status.snapshot_ms
     )}
  end

  def handle_info(:batch, socket) do
    Process.send_after(self(), :batch, 1500)
    {:noreply, assign(socket, batch: OtaBatch.status(), info: BadgeOta.info())}
  end

  def handle_info(_msg, socket), do: {:noreply, socket}

  # --- Helpers ---

  defp default_ip do
    case BadgeOta.local_ips() do
      [ip | _] -> BadgeOta.format_ip(ip)
      [] -> ""
    end
  end

  defp default_port do
    case HerzSchwarmWeb.Endpoint.config(:http) do
      opts when is_list(opts) -> Keyword.get(opts, :port, @default_port)
      _ -> @default_port
    end
  end

  defp parse_ip(str) do
    case BadgeOta.parse_ip(str) do
      {:ok, ip} -> {:ok, ip}
      :error -> {:error, :invalid_ip}
    end
  end

  defp parse_port(str) do
    case Integer.parse(String.trim(str)) do
      {port, ""} when port in 1..65_535 -> {:ok, port}
      _ -> {:error, :invalid_port}
    end
  end

  defp upload_ready?(assigns) do
    assigns.uploads.firmware.entries != [] and
      Enum.all?(assigns.uploads.firmware.entries, & &1.done?)
  end

  defp can_trigger?(assigns) do
    assigns.bridge_connected and assigns.info != nil and assigns.key_configured
  end

  defp tone(:current), do: "badge-ok"
  defp tone(:older), do: "bg-yellow-900 text-yellow-200"
  defp tone(:legacy), do: "badge-err"
  defp tone(_), do: "badge-info"

  defp store_error_text(:busy), do: "Ein Update läuft."

  defp store_error_text(:profile),
    do: "Privater OTA-Build mit passendem Schlüssel und Update-WLAN nötig."

  defp store_error_text(:no_store), do: "Keine Ablage konfiguriert (badge_ota_dir)."
  defp store_error_text(:empty_image), do: "Die Datei ist leer."
  defp store_error_text(:image_too_large), do: "Die Datei ist größer als der App-Slot der Badges."

  defp store_error_text(:not_an_esp_image),
    do: "Keine gültige ESP32-Firmware (erwartet: Herz_Schwarm_CCC_V.ino.bin)."

  defp store_error_text(:no_version_marker),
    do: "Versionskennung fehlt, ist ungültig oder mehrfach vorhanden."

  defp store_error_text(:usb_only),
    do: "USB-Firmware ohne Funk-Update. Bitte ein OTA-Release bauen."

  defp store_error_text(:debug_image), do: "Debug-Build erkannt. Bitte ein OTA-Release hochladen."

  defp store_error_text(:missing_capability),
    do: "OTA-Kennung fehlt. Bitte Firmware ab 1.9.0 neu bauen."

  defp store_error_text(:ambiguous_capability), do: "Mehrere Gerätekennungen gefunden."
  defp store_error_text(:unsupported_image), do: "Gerätetyp oder Protokoll nicht unterstützt."

  defp store_error_text({:read_failed, reason}), do: "Datei nicht lesbar: #{inspect(reason)}"
  defp store_error_text(reason), do: "Ablegen fehlgeschlagen: #{inspect(reason)}"

  defp trigger_error_text(:invalid_ip), do: "Ungültige Adresse (erwartet z. B. 192.168.4.1)."
  defp trigger_error_text(:invalid_port), do: "Ungültiger Port (1–65535)."
  defp trigger_error_text(:no_image), do: "Noch keine Badge-Firmware abgelegt."
  defp trigger_error_text(:no_key), do: "Kein Schlüssel gesetzt (BADGE_OTA_KEY)."

  defp trigger_error_text(reason) when reason in [:not_connected, :bridge_down],
    do: "Bridge getrennt."

  defp trigger_error_text(reason), do: "Senden fehlgeschlagen: #{inspect(reason)}"

  defp upload_error_text(:too_large), do: "Datei ist größer als 2 MB."
  defp upload_error_text(:not_accepted), do: "Nur .bin-Dateien erlaubt."
  defp upload_error_text(:too_many_files), do: "Nur eine Datei erlaubt."
  defp upload_error_text(other), do: "Upload-Fehler: #{inspect(other)}"

  defp format_bytes(n) when n >= 1024 * 1024, do: "#{Float.round(n / 1024 / 1024, 2)} MB"
  defp format_bytes(n) when n >= 1024, do: "#{Float.round(n / 1024, 1)} kB"
  defp format_bytes(n), do: "#{n} B"
end
