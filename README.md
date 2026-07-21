# ComfyUI + FLUX, CUDA 12.8 Docker image

Reprodukálható, Linux `amd64`, Vast.ai-kompatibilis ComfyUI image NVIDIA
Blackwell, Ada és Ampere GPU-khoz. Az alapértelmezett attention backend a PyTorch
natív SDPA. Az image nem tartalmaz modellt, workflow-t, bemeneti/kimeneti képet
vagy secretet, és futás közben nem frissít Git repositorykat.

## Rögzített baseline

| Összetevő | Rögzítés |
|---|---|
| Alap image | `nvidia/cuda:12.8.1-cudnn-devel-ubuntu24.04@sha256:24c8e...` |
| Ubuntu csomagforrás | hivatalos snapshot `20260720T000000Z` |
| Python | 3.12 |
| CUDA / cuDNN | 12.8.1 / 9 |
| PyTorch / Vision / Audio | 2.11.0 / 0.26.0 / 2.11.0, hivatalos `cu128` wheel |
| ONNX Runtime | kizárólag `onnxruntime-gpu==1.23.2` |
| InsightFace | 0.7.3 |
| ComfyUI | teljes commit SHA a `versions.env` fájlban |
| Custom node-ok | teljes commit SHA a két lock fájlban |

A döntés forrásai: az [NVIDIA CUDA image](https://hub.docker.com/r/nvidia/cuda),
az [NVIDIA Blackwell/CUDA 12.8 release notes](https://docs.nvidia.com/deeplearning/frameworks/pytorch-release-notes/rel-25-02.html),
a [PyTorch hivatalos CUDA 12.8 wheel mátrixa](https://pytorch.org/get-started/previous-versions/),
az [ONNX Runtime CUDA/cuDNN kompatibilitási táblája](https://onnxruntime.ai/docs/execution-providers/CUDA-ExecutionProvider.html),
valamint a [ComfyUI rendszerkövetelményei](https://docs.comfy.org/installation/system_requirements).
Az ONNX Runtime 1.19-től a PyPI GPU-csomag alapértelmezettje CUDA 12.x; a
cuDNN 9 build PyTorch 2.4 vagy újabb CUDA 12.x builddel használható. A választott
1.23.2 kiadásnak van CPython 3.12/Linux x86-64 wheelje.

xFormers és FlashAttention nincs telepítve: ehhez a konkrét
PyTorch/CUDA/Blackwell kombinációhoz a projekt nem vállal külön wheel provenance-t
és tesztmátrixot. A PyTorch wheel több CUDA-architektúrát támogat; a tényleges
Blackwell/Ada/Ampere ellenőrzést mindig a célgépen futtasd le.

## Tartalom és adatelrendezés

Kötelező node-ok: ComfyUI-ReActor (hivatalos SFW repository, módosítás nélkül),
Impact Pack, ControlNet Auxiliary Preprocessors, rgthree-comfy, KJNodes és ComfyUI
Essentials. A ComfyUI Manager függősége települ, az indítás `--enable-manager`
kapcsolóval történik. A Managerrel végzett futásidejű módosítás megszüntetné a
reprodukálhatóságot; a production image `custom_nodes` fái ezért image-rétegben,
nem a `/data` volume-on vannak. Új node-ot buildkor, lockolt commitból adj hozzá.

Az összes tartós adat a konfigurálható `DATA_DIR` alatt van, alapértéke `/data`:

```text
/data/models/{diffusion_models,checkpoints,text_encoders,clip,clip_vision,vae}
/data/models/{loras,controlnet,ipadapter,insightface,facerestore_models,upscale_models}
/data/{input,output,workflows,user,cache,manifests}
```

Az `extra_model_paths.yaml` a template strukturált YAML-beolvasásával készül;
nincs shelles szöveghelyettesítés. A futó ComfyUI alapból a 0. GPU-t használja.

## Előfeltételek

### Linux / Vast.ai

- `amd64` Linux;
- CUDA 12.8-kompatibilis NVIDIA driver (Blackwellnél R570 vagy újabb ajánlott);
- Docker Engine és NVIDIA Container Toolkit;
- elegendő tárhely: a devel base és a Python/CUDA függőségek miatt a build nagy;
- a modellekhez külön, tartós tárhely és megfelelő licencek.

### Windows 11 + Docker Desktop + WSL2

1. Engedélyezd a virtualizációt, telepítsd a WSL2-t és egy Linux disztribúciót.
2. Telepíts friss, WSL2-t támogató NVIDIA Windows drivert. WSL-be ne telepíts
   külön Linux display drivert.
3. Docker Desktopban kapcsold be a WSL2 engine-t és a kiválasztott disztribúció
   integrációját.
4. Ellenőrizd: `docker run --rm --gpus all nvidia/cuda:12.8.1-base-ubuntu24.04 nvidia-smi`.
5. A projektet lehetőleg a WSL ext4 fájlrendszerében buildeld a gyorsabb I/O miatt.

## Helyi build és futtatás

```bash
cp .env.example .env
docker build --platform linux/amd64 -t comfyui-flux:local-cu128 .
docker compose up -d
docker compose logs -f comfyui
```

Opcionális node-okkal (IPAdapter Plus, PuLID, InstantID, x-flux):

```bash
docker build --platform linux/amd64 \
  --build-arg INCLUDE_OPTIONAL_NODES=true \
  -t comfyui-flux:optional-cu128 .
```

Közvetlen GPU-futtatás:

```bash
docker run --rm --gpus all --name comfyui \
  -p 127.0.0.1:8188:8188 \
  -v "$(pwd)/data:/data" \
  --env-file .env \
  comfyui-flux:local-cu128
```

A `127.0.0.1` bind szándékos: a ComfyUI-t ne tedd hitelesítés nélkül közvetlenül
nyilvános internetre. Használj SSH tunnelt vagy hitelesített/TLS reverse proxyt.

### GPU smoke test

Futó containerben:

```bash
docker exec comfyui /usr/local/lib/comfyui-flux/gpu-smoke-test.sh
```

A teszt ellenőrzi a torch importot, CUDA-t, GPU-nevet, compute capabilityt,
tenzorműveletet, InsightFace/ONNX CUDA providert, a kötelező node-ok importját,
ComfyUI-indítást és a `/system_stats` HTTP-választ. A GitHub-hosted runner CPU-s,
ezért ott a `--cpu` mód csak import/build/HTTP smoke teszt; valódi GPU-eredménynek
nem tekinthető.

## Modell manifest

Másold a példát a tartós volume-ra, majd cseréld ki minden placeholderét:

```bash
mkdir -p data/manifests
cp manifests/models.example.json data/manifests/models.json
sha256sum /path/to/model.safetensors
stat -c %s /path/to/model.safetensors
```

Minden bejegyzéshez relatív `/data`-útvonal, HTTPS URL, pontos bájtméret és
SHA-256 kell. A letöltő zárolást használ, csak hiányzó fájlt tölt `.part` névre,
méretet és hash-t ellenőriz, majd ugyanazon fájlrendszeren atomikusan átnevez.
Hibás meglévő fájlt nem ír felül csendben. A `HF_TOKEN` csak Hugging Face
Authorization headerben szerepel és nem kerül logba vagy image layerbe.

Az image szándékosan nem tölt le ReActor/InsightFace modellt. A manifestbe se
tegyél ilyen súlyt addig, amíg a modelllicencet és a felhasználás jogalapját nem
ellenőrizted.

A rögzített upstream ReActor/InsightFace forrásfájlokat nem módosítjuk. Egy külön
Python `sitecustomize` guard viszont fail-closed módon blokkolja az ismert upstream
ReActor/InsightFace modell-URL-ek automatikus elérését (beleértve a safety modell
automatikus letöltését is). A safety funkció nincs kikapcsolva: a szükséges,
jogszerűen használható safety fájlokat is előre, ellenőrzött manifestből vagy
tartós volume-ról kell biztosítani; hiányukban a ReActor művelet hibával áll le.

## Backblaze B2, Cloudflare R2 és S3

Az indítás az `S3_MODEL_PREFIX` objektumait nem destruktív `rclone copy
--ignore-existing` művelettel másolja `/data/models` alá. Hiányzó S3-konfiguráció
nem állítja meg az indítást, kivéve `REQUIRE_MODEL_SYNC=true` esetén. A script nem
írja ki a kulcsokat.

Backblaze B2 példa:

```dotenv
S3_ENDPOINT=https://s3.eu-central-003.backblazeb2.com
S3_BUCKET=my-comfy-private
AWS_ACCESS_KEY_ID=...
AWS_SECRET_ACCESS_KEY=...
AWS_DEFAULT_REGION=eu-central-003
S3_MODEL_PREFIX=models/
```

Cloudflare R2 példa:

```dotenv
S3_ENDPOINT=https://ACCOUNT_ID.r2.cloudflarestorage.com
S3_BUCKET=my-comfy-private
AWS_ACCESS_KEY_ID=...
AWS_SECRET_ACCESS_KEY=...
AWS_DEFAULT_REGION=auto
S3_MODEL_PREFIX=models/
```

Előre elkészített `rclone.conf` is használható:

```bash
export RCLONE_CONFIG_BASE64="$(base64 -w0 ~/.config/rclone/rclone.conf)"
export RCLONE_REMOTE=myremote
```

A hozzáférési kulcsot külön erre a bucketre korlátozd. A runtime letöltőnek csak
list/read jogosultság kell; feltöltéshez külön kulcs ajánlott, kizárólag az output
prefixre write joggal. Ne adj bucket-delete, lifecycle-admin vagy account-admin
jogot. B2-ben Application Key bucket- és prefixkorlátozást, R2-ben bucketre
szűkített token permissiont használj.

Kézi, nem destruktív mentés:

```bash
docker exec comfyui /usr/local/lib/comfyui-flux/s3-upload.sh
```

Alapból csak `/data/output` és `/data/workflows` töltődik fel. A script `copy`
műveletet használ, távoli fájlt nem töröl. A modelleket tartós `/data` volume-on
és/vagy read-only model bucketben tartsd; az outputot rendszeresen mentsd.

## Vast.ai Template

Ajánlott: ellenőrzött szolgáltató, Secure Cloud, megfelelő reliability score,
titkosított/tartós volume, szükséges driver és legalább 8188-as belső port. A
48 GB-os RTX PRO 5000 Blackwell az elsődleges cél. A host „CUDA 13.0 max” jelzése
nem jelenti azt, hogy CUDA 13-as user-space library kell: az image CUDA 12.8-at
használ, amelyet egy kompatibilis újabb driver futtat.

Template-beállítások:

- image: `ghcr.io/OWNER/comfyui-flux:VERSION-cu128`;
- disk/volume mount: `/data`;
- internal port: `8188`;
- `COMFYUI_CUDA_DEVICE=0`;
- a secret értékeket a Vast környezeti változói/secret kezelője adja át;
- a 8188-as portot csak Vast proxyval, SSH tunnellel vagy hitelesített reverse
  proxyval tedd elérhetővé.

### A) Docker ENTRYPOINT mód

Az image saját `tini -> entrypoint.sh -> ComfyUI` lánca automatikusan fut. Ez nem
indít SSH-t vagy Jupytert. A `/data` könyvtárak, model path konfiguráció, opcionális
S3 copy és manifest ellenőrzés induláskor elkészül.

### B) Jupyter + SSH vagy SSH mód

Ezek a Vast módok felülírhatják az image ENTRYPOINT-ját. On-start script:

```bash
env >> /etc/environment
exec /usr/local/bin/start-comfyui.sh
```

Az `env >> /etc/environment` a Vast által adott környezet megőrzéséhez kell;
ügyelj arra, hogy az `/etc/environment` ne kerüljön később logba vagy artifactba.

## Több GPU

Négy 48 GB-os GPU nem egyetlen 192 GB-os memóriatér. Az alap image egy ComfyUI
processzt indít és `COMFYUI_CUDA_DEVICE=0`-t használ. Külön processz indítható
GPU-nként, külön porttal és lehetőleg külön user/output/cache könyvtárral:

```bash
docker run -d --gpus '"device=0"' -p 127.0.0.1:8188:8188 \
  -e COMFYUI_CUDA_DEVICE=0 -v comfy0:/data IMAGE
docker run -d --gpus '"device=1"' -p 127.0.0.1:8189:8188 \
  -e COMFYUI_CUDA_DEVICE=0 -v comfy1:/data IMAGE
```

A második containerben is `0` a látható eszköz indexe. Közös read-only model
volume használható, de output/user/cache írásra ne ossz meg zárolás nélküli
könyvtárat. Automatikus multi-GPU ütemező nincs beépítve.

## GHCR és GitHub Actions

A workflow Buildxszel `linux/amd64` image-et épít és GHA cache-t használ. Pull
requestnél csak épít/tesztel; `main` pushnál vagy `v*` release tagnél a sikeres
CPU smoke, SBOM és Trivy vizsgálat után publikál. A workflow jogai:
`contents: read`, `packages: write`, `security-events: write`. Minden külső action
teljes commit SHA-ra van rögzítve.

Példa tagek:

```text
ghcr.io/owner/comfyui-flux:1.0.0-cu128
ghcr.io/owner/comfyui-flux:sha-1a2b3c4-cu128
```

Publikálás release taggel:

```bash
git tag v1.0.0
git push origin v1.0.0
```

Nyilvános image:

```bash
docker pull ghcr.io/OWNER/comfyui-flux:1.0.0-cu128
```

Privát image: készíts legalább `read:packages` jogosultságú, minimális scope-ú
tokent, majd:

```bash
printf '%s' "$GHCR_TOKEN" | docker login ghcr.io -u OWNER --password-stdin
docker pull ghcr.io/OWNER/comfyui-flux:1.0.0-cu128
docker logout ghcr.io
```

Tokent ne tegyél `.env`-be, Dockerfile-ba, build argumentumba vagy Git historyba.
A GitHub Actions publikálás a rövid életű `GITHUB_TOKEN`-t használja.

## Környezeti változók

| Név | Alapérték | Jelentés |
|---|---|---|
| `DATA_DIR` | `/data` | Tartós adatok gyökere |
| `COMFYUI_HOST` / `COMFYUI_PORT` | `0.0.0.0` / `8188` | Listen cím és port |
| `COMFYUI_CUDA_DEVICE` | `0` | Egyetlen ComfyUI processz GPU indexe |
| `COMFYUI_EXTRA_ARGS` | üres | Egyszerű whitespace-tokenekre bontott extra CLI argumentumok |
| `PUID` / `PGID` | `1000` / `1000` | A nem root ComfyUI processz és `/data` tulajdonosa |
| `ENABLE_MODEL_DOWNLOAD` | `true` | Manifest feldolgozása |
| `MODEL_MANIFEST` | `/data/manifests/models.json` | Manifest helye |
| `REQUIRE_MODEL_SYNC` | `false` | S3-hiány legyen-e fatális |
| `S3_ENDPOINT`, `S3_BUCKET` | üres | B2/R2/S3 kapcsolat |
| `S3_MODEL_PREFIX` | `models/` | Letöltési prefix |
| `S3_OUTPUT_PREFIX` | `outputs/` | Feltöltési prefix |
| `AWS_*`, `RCLONE_CONFIG_BASE64`, `HF_TOKEN` | üres | Secretek; soha nem logoljuk |

Az `ALLOW_CPU=true` csak CI/diagnosztikai mód, production indításhoz ne használd.

## Hibakeresés

### CUDA / Blackwell

```bash
nvidia-smi
docker exec comfyui python -c 'import torch; print(torch.__version__, torch.version.cuda, torch.cuda.get_device_name())'
```

Ha `nvidia-smi` hiányzik, ellenőrizd az NVIDIA Container Toolkitet és a `--gpus`
kapcsolót. Ha `torch.cuda.is_available()` hamis, ellenőrizd a driververziót,
device mappinget és a container logot. Ne telepíts véletlenszerű CUDA 13-as torch
csomagot a CUDA 12.x ONNX stack mellé.

### ONNX Runtime / ReActor

```bash
docker exec comfyui python - <<'PY'
import importlib.metadata as m
import torch, onnxruntime as ort, insightface
print(torch.version.cuda, ort.__version__, ort.get_available_providers())
print([d.metadata['Name'] for d in m.distributions() if 'onnxruntime' in d.metadata['Name'].lower()])
PY
```

Pontosan egy disztribúciót, `onnxruntime-gpu`-t és GPU-n
`CUDAExecutionProvider`-t kell látnod. A ReActor modelleket ne várd az image-ben;
tedd őket a dokumentált `/data/models/insightface` vagy
`/data/models/facerestore_models` könyvtárba a node dokumentációja és a licenc
alapján. A ReActor safety funkciói nincsenek módosítva vagy kikapcsolva.

### Jogosultság és healthcheck

```bash
docker inspect --format '{{json .State.Health}}' comfyui
docker exec comfyui id
docker exec comfyui find /data -maxdepth 2 -printf '%u:%g %m %p\n' | head
```

Állítsd a host volume tulajdonosához illeszkedő `PUID`/`PGID` értéket. Lassú első
indulásnál a modellcopy/ellenőrzés és a custom node import lehet az ok; nézd a
logot, de secretet ne másolj hibajegybe.

## Biztonság és licencek

- Secret nincs commitolva, build argumentumba vagy image layerbe másolva.
- A `.dockerignore` kizárja a `.env` és `data` tartalmat.
- A ComfyUI root setup után `PUID:PGID` alatt fut; a `tini` és az `exec` helyes
  SIGTERM/SIGINT kezelést ad.
- A 8188-as porton a ComfyUI nem biztosít automatikusan internet-facing authot.
- A Manager elérhető, de productionben csak új, lockolt rebuilddel módosíts node-ot.
- FLUX/CLIP/VAE/LoRA/ControlNet/IPAdapter/PuLID/InsightFace súly nem része az image-nek.
- Részletes külső komponens- és modelllicenc figyelmeztetések:
  [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

Az InsightFace könyvtár kódlicence és az upstream előre tanított modellek licence
nem azonos; az upstream pretrained modellek kereskedelmi használata korlátozott
lehet. Biometrikus/arcadat használat előtt szerezz megfelelő hozzájárulást és
jogi/licenc felülvizsgálatot.
