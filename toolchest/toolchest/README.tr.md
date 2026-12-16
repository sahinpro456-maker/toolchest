# Toolchest

**Roblox için küçük, bağımlılıksız ve tamamen tip tanımlı Luau modülleri.**
Hemen hemen her oyunda yeniden yazılan yardımcı araçlar; bir kez, düzgünce yazılmış, test edilmiş ve belgelenmiş hâlde.

[English README](README.md) · [API referansı](docs/API.md) · [Değişiklik günlüğü](CHANGELOG.md)

| Modül | Ne yapar? |
| --- | --- |
| **Signal** | Tip tanımlı olaylar (events). Thread'leri yeniden kullanır, hataları izole eder, tetiklenirken bağlantı koparmak güvenlidir. |
| **Janitor** | Bağlantıları, Instance'ları, thread'leri ve fonksiyonları tek çağrıyla temizler. |
| **Validate** | RemoteEvent / RemoteFunction girdisi için şema kontrolü (istemciye asla güvenme). |
| **RateLimiter** | Oyuncu başına (veya herhangi bir anahtar başına) hız sınırı ve bekleme süresi (cooldown). |
| **Retry** | DataStore / HTTP çağrılarını üstel bekleme (exponential backoff) ve jitter ile yeniden dener. |
| **WeightedRandom** | Ağırlıklı ödül tabloları ve "pity" sayaçları (garantili düşme sistemi). |
| **Format** | `1.5K`, `1.234.567`, `1:02:05`, `1sa 2dk` gibi okunabilir sayı ve süre metinleri. |
| **TableUtil** | deepCopy, deepMerge, deepEqual, deepFreeze, shuffle, chunk, groupBy ve daha fazlası. |
| **StateMachine** | Doğrulanmış geçişleri olan sonlu durum makinesi. |

## Neden Toolchest?

- **Bağımsız modüller.** Hiçbir modül diğerini `require` etmez. Tüm paketi kurabilir ya da tek bir dosyayı kopyalayabilirsin.
- **`--!strict` ve tamamen tipli.** `Signal<string, number>`, `Result<T>` birleşik tipleri, tiplerini koruyan generic'ler.
- **Deterministik ve test edilmiş.** Rastgelelik, zaman ve bekleme dışarıdan verilebilir; böylece mantık birim testlerde çalışır (rastgele girdili model tabanlı testler dahil 180'den fazla test, CI'da [Lune](https://lune-org.github.io/docs) ile).
- **Sessizce hata yutmaz.** Yanlış kullanım çağrı yerinde net bir hata verir. Temizlik ve callback hataları raporlanır.
- **Önce sunucu güvenliği.** `Validate`, `RateLimiter` ve sunucu tarafı `WeightedRandom`, exploit kullananların her remote'u istediği veriyle tetikleyebilmesi yüzünden var. Varsayılanlar güvenli: string / dizi / map boyut sınırları, NaN'a karşı korumalı `Vector3` / `CFrame` kontrolleri.

## Kurulum

### Wally

```toml
[dependencies]
Toolchest = "wally-kullanici-adin/toolchest@0.1.0"
```

### Rojo / elle

`src` klasörünü projene `Toolchest` adıyla kopyala (örneğin `ReplicatedStorage/Packages/Toolchest`).
Hazır `default.project.json` dosyası `src` klasörünü `Toolchest` modülüne eşler.

### Sadece tek modül

`src/` içindeki her dosya tek başına çalışır. `Signal.luau` dosyasını oyununa kopyalayıp `require` etmen yeterli.

## Hızlı başlangıç

```lua
local Toolchest = require(ReplicatedStorage.Packages.Toolchest)
local Signal, Janitor, Validate = Toolchest.Signal, Toolchest.Janitor, Toolchest.Validate
```

Editörde tip bilgisinin tam görünmesi için ihtiyacın olan modülü doğrudan `require` et:

```lua
local Signal = require(ReplicatedStorage.Packages.Toolchest.Signal)
local scored: Signal.Signal<Player, number> = Signal.new()
```

### RemoteEvent'i güvene al (Validate + RateLimiter)

```lua
local V = Toolchest.Validate
local RateLimiter = Toolchest.RateLimiter

local buyRequest = V.object({
	itemId = V.string(1, 40),
	quantity = V.integer(1, 99),
})
local limiter = RateLimiter.new({ capacity = 5, refillPerSecond = 1 })

buyRemote.OnServerEvent:Connect(function(player, payload)
	if not limiter:Consume(player) then
		return -- çok fazla istek
	end
	local ok, err = buyRequest(payload)
	if not ok then
		warn(player.Name, err) -- "value.quantity: expected integer, got string"
		return
	end
	-- payload.itemId ve payload.quantity artık güvenle kullanılabilir
end)

Players.PlayerRemoving:Connect(function(player)
	limiter:Remove(player) -- önemli: yoksa Player bellekte kalır
end)
```

### Her şeyi tek seferde temizle (Janitor)

```lua
local janitor = Janitor.new()
janitor:Add(RunService.Heartbeat:Connect(update))
local effect = janitor:Add(Instance.new("Part"))
janitor:Add(function() print("temizlendi") end)

janitor:Destroy() -- bağlantıyı koparır, parçayı yok eder, "temizlendi" yazar
```

### Veriyi güvenle yükle (Retry)

```lua
local result = Toolchest.Retry.run(function()
	return store:GetAsync(key)
end, { attempts = 5, baseDelay = 1 })

if result.ok then
	print("yüklendi", result.value)
else
	warn(result.attempts, "denemeden sonra yüklenemedi:", result.error)
end
```

### Garantili ödül (WeightedRandom)

```lua
local random = Random.new()
local rng = function() return random:NextNumber() end

local loot = Toolchest.WeightedRandom.new({
	{ item = "Common", weight = 70 },
	{ item = "Rare", weight = 25 },
	{ item = "Legendary", weight = 5 },
}, rng)
print(loot:Roll(), loot:GetProbability("Rare")) --> örn. "Common" 0.25

-- %1 şanslı, 90. çekilişte garanti, 75'ten sonra şansı artan eşya
local pity = Toolchest.WeightedRandom.pity(
	{ baseChance = 0.01, softPityStart = 75, softPityStep = 0.06, hardPity = 90 },
	rng,
	savedCount -- sayacı oyuncunun verisinden yükle
)
if pity:Roll() then grantLegendary() end
```

### Okunabilir sayılar (Format)

```lua
local Format = Toolchest.Format
Format.abbreviate(1_250_000) --> "1.3M"
Format.commas(1234567)       --> "1,234,567"
Format.commas(1234567.5, ".", ",") --> "1.234.567,5"  (Türkçe biçim)
Format.clock(3725)           --> "1:02:05"
Format.duration(3725)        --> "1h 2m 5s"
Format.parseAbbreviated("2.5k") --> 2500
```

Tam ve açıklamalı bir sunucu script'i için [`examples/SecureShop.server.luau`](examples/SecureShop.server.luau) dosyasına bak.
Daha fazlası için [API referansına](docs/API.md) bak.

## Tasarım notları

- **Sunucu yetkisi.** Para, ödül veya hasar kararı veren her şey sunucuda çalışmalı. `Validate`, `RateLimiter` ve `WeightedRandom` bunun için tasarlandı.
- **Dışarıdan verilen rastgelelik ve zaman.** Fonksiyonlar `rng: () -> number` (`[0, 1)` döner) ile `clock` / `wait` seçeneklerini alır. Oyunda `Random` nesnesi veya `os.clock` verirsin, testte sahte bir tane.
- **Gizli global durum yok.** Tek istisna `Signal`'in ortak thread havuzu ve isteğe bağlı hata yöneticisi.

## Geliştirme

```sh
lune run tests/run    # testleri çalıştır
stylua src tests      # biçimlendir
```

Detaylar için [CONTRIBUTING.md](CONTRIBUTING.md) dosyasına bak.

## Lisans

[MIT](LICENSE)
