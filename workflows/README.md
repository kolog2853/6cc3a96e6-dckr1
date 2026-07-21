# Workflow-k

Ez a könyvtár csak dokumentációt tartalmaz. Felhasználói workflow nem épül az
image-be. Futáskor a tartós workflow-k helye `/data/workflows`; a ComfyUI saját
felhasználói állapota pedig `/data/user` alatt található.

A workflow JSON mellett tarts külön jegyzéket a szükséges modellekről, node-okról,
licencekről és SHA-256 értékekről. Az opcionális node-okat csak tudatosan, az
`INCLUDE_OPTIONAL_NODES=true` build argumentummal építsd be.
