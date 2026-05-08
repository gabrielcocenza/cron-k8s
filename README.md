# juju-k8s Docker Image

A minimal, secure Ubuntu-based Docker image that bundles the
[Juju K8s CLI](https://launchpad.net/juju) binary (`juju-3.6.8-k8s-amd64`).

The image uses a **multi-stage build**: tools used only at build time (`curl`,
`xz-utils`) are discarded and are **not present** in the final image.

---

## Build locally

```bash
docker build -t juju-k8s:3.6.8 .
```

To override the Juju version or architecture:

```bash
docker build \
  --build-arg JUJU_VERSION=3.6.8 \
  --build-arg JUJU_ARCH=amd64 \
  -t juju-k8s:3.6.8 .
```

Verify the binary works:

```bash
docker run --rm juju-k8s:3.6.8 version
```

---

## Publish to Docker Hub

### 1. Log in to Docker Hub

```bash
docker login
```

### 2. Tag the image

Replace `<your-dockerhub-user>` with your Docker Hub username or organisation.

```bash
docker tag juju-k8s:3.6.8 <your-dockerhub-user>/juju-k8s:3.6.8
docker tag juju-k8s:3.6.8 <your-dockerhub-user>/juju-k8s:latest
```

### 3. Push

```bash
docker push <your-dockerhub-user>/juju-k8s:3.6.8
docker push <your-dockerhub-user>/juju-k8s:latest
```

The image is now publicly available at
`docker.io/<your-dockerhub-user>/juju-k8s:3.6.8`.

---

## Use the image in Kubernetes

### 1. Create a Secret from the local Juju data directory

Package the contents of `~/.local/share/juju/` into a Kubernetes Secret so the
pod can authenticate with Juju controllers without baking credentials into the
image.

```bash
kubectl create secret generic juju-data \
  --from-file=$HOME/.local/share/juju/ \
  --namespace=<your-namespace>
```

> **Tip:** Re-run this command (add `--dry-run=client -o yaml | kubectl apply -f -`) whenever
> your local Juju credentials change.

### 2. Pod (one-shot run)

```yaml
apiVersion: v1
kind: Pod
metadata:
  name: juju-status
  namespace: <your-namespace>
spec:
  restartPolicy: Never
  volumes:
    - name: juju-data
      secret:
        secretName: juju-data
    - name: juju-data-writable
      emptyDir: {}
  initContainers:
    - name: juju-init
      image: busybox
      command:
        - sh
        - -c
        - |
          cp /juju-secret/* /root/.local/share/juju/
          mkdir -p /root/.local/share/juju/ssh
      volumeMounts:
        - name: juju-data
          mountPath: /juju-secret
          readOnly: true
        - name: juju-data-writable
          mountPath: /root/.local/share/juju
  containers:
    - name: juju
      image: <your-dockerhub-user>/juju-k8s:3.6.8
      imagePullPolicy: IfNotPresent
      args: ["status", "--format=json"]
      volumeMounts:
        - name: juju-data-writable
          mountPath: /root/.local/share/juju
```

### 3. CronJob (scheduled run)

```yaml
apiVersion: batch/v1
kind: CronJob
metadata:
  name: juju-cron
  namespace: <your-namespace>
spec:
  schedule: "0 * * * *"          # every hour — adjust as needed
  jobTemplate:
    spec:
      template:
        spec:
          restartPolicy: OnFailure
          volumes:
            - name: juju-data
              secret:
                secretName: juju-data
            - name: juju-data-writable
              emptyDir: {}
          initContainers:
            - name: juju-init
              image: busybox
              command:
                - sh
                - -c
                - |
                  cp /juju-secret/* /root/.local/share/juju/
                  mkdir -p /root/.local/share/juju/ssh
              volumeMounts:
                - name: juju-data
                  mountPath: /juju-secret
                  readOnly: true
                - name: juju-data-writable
                  mountPath: /root/.local/share/juju
          containers:
            - name: juju
              image: <your-dockerhub-user>/juju-k8s:3.6.8
              imagePullPolicy: IfNotPresent
              args: ["status", "--format=json"]
              volumeMounts:
                - name: juju-data-writable
                  mountPath: /root/.local/share/juju
```

Apply with:

```bash
kubectl apply -f cronjob.yaml
```

---

## Tips

| Topic | Guidance |
|-------|----------|
| **Pinned tag vs `latest`** | Prefer `3.6.8` in manifests for reproducibility |
| **Private registry** | Replace `docker.io` with your registry host and add an `imagePullSecret` |
| **Upgrade Juju version** | Rebuild passing `--build-arg JUJU_VERSION=<new>` and push a new tag |
| **Rotating credentials** | Delete and recreate the `juju-data` Secret when credentials change |

---

## Build as a Rock (OCI via Rockcraft)

As an alternative to the Dockerfile, a [`rockcraft.yaml`](./rockcraft.yaml) is
provided that builds a **chiselled rock** — a minimal, hardened OCI image with
no package manager and only the exact filesystem slices required to run `juju`.

### Prerequisites

- [Rockcraft](https://snapcraft.io/rockcraft) installed (`snap install rockcraft --classic`)
- [LXD](https://documentation.ubuntu.com/lxd/) installed and initialised
- [skopeo](https://github.com/containers/skopeo) installed (or use the one
  bundled with Rockcraft: `rockcraft.skopeo`)

### Build

```bash
rockcraft pack
```

This produces a `.rock` OCI archive (e.g. `juju-k8s_3.6.8_amd64.rock`).

### Load into Docker

```bash
sudo rockcraft.skopeo --insecure-policy copy \
  oci-archive:juju-k8s_3.6.8_amd64.rock \
  docker-daemon:juju-k8s:3.6.8-rock
```

### Verify

```bash
docker run --rm juju-k8s:3.6.8-rock version
```

### Key differences from the Dockerfile

| Aspect | Dockerfile | Rock (`rockcraft.yaml`) |
|--------|-----------|-------------------------|
| Base image | `ubuntu:24.04` (full) | `bare` + chisel slices (minimal) |
| Build isolation | Multi-stage (`builder` stage) | `build-base: ubuntu@24.04` (build env discarded) |
| CA certificates | `apt install ca-certificates` | `ca-certificates_data` chisel slice |
| Entrypoint | Docker `ENTRYPOINT` | `entrypoint-command` (via Pebble) |
| Version override | `--build-arg JUJU_VERSION=…` | Edit `version:` and `source:` in `rockcraft.yaml` |
