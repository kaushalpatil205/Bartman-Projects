# TrackPoint EKS Migration: Complete Project Documentation

## 1. Project Purpose & Overview

### The Starting State
"TrackPoint" is a critical delivery-truck tracking application used by dispatchers to route drivers and update customers. Originally, this application was running as a single Python Flask process on a single Amazon EC2 instance. This setup was incredibly fragile: if the application crashed or the EC2 instance failed, the tracking system went offline entirely. It stayed offline until a human engineer noticed the failure, SSH'd into the server, and manually restarted the process.

### The Goal
The objective of this project was to migrate TrackPoint to a managed Kubernetes cluster (Amazon EKS). We didn't just want to "run" the code in containers; we wanted to build a **resilient, highly available, and self-healing architecture**.

### The Core Concept: The Reconciliation Loop
By moving to Kubernetes, we handed over the responsibility of monitoring the application to the **Kubernetes Control Plane**. We write YAML manifests to declare our *desired state* (e.g., "I want exactly 2 Flask pods running at all times"). Kubernetes constantly monitors the *actual state* of the cluster. If a worker node dies or a container crashes, the actual state no longer matches the desired state. Kubernetes' **reconciliation loop** automatically intervenes—spinning up new pods or restarting containers—without any human intervention.

---

## 2. Line-by-Line Code Breakdown

Below is a detailed, line-by-line explanation of every Kubernetes manifest we created to achieve this architecture.

### 2.1 Logical Isolation: `01-namespace.yaml`

A Namespace gives our application its own logical boundary within the cluster, preventing naming collisions with other teams.

```yaml
apiVersion: v1            # The version of the Kubernetes API we are using to create this object.
kind: Namespace           # Specifies the type of Kubernetes object we want to create.
metadata:                 # Data that helps uniquely identify the object.
  name: trackpoint        # The actual name of the namespace. All future resources will be placed here.
```

---

### 2.2 Configuration Decoupling: `02-config-and-secret.yaml`

Hardcoding database credentials or connection strings into application code is a bad practice. We use ConfigMaps and Secrets to decouple this data, allowing the same Docker image to be used across multiple environments.

```yaml
apiVersion: v1
kind: ConfigMap                 # Used to store non-confidential data in key-value pairs.
metadata:
  name: trackpoint-db-config    # The name we will use to reference this ConfigMap later.
  namespace: trackpoint         # Places this object in our dedicated namespace.
data:                           # The actual configuration values.
  DB_HOST: "trackpoint-postgres" # The internal DNS name of our database Service (CoreDNS will resolve this).
  DB_PORT: "5432"               # The port PostgreSQL listens on.
  DB_NAME: "trackpoint"         # The name of the database the app should connect to.
---                             # Separates multiple Kubernetes objects in a single file.
apiVersion: v1
kind: Secret                    # Used to store sensitive data like passwords or API keys.
metadata:
  name: trackpoint-db-secret
  namespace: trackpoint
type: Opaque                    # Indicates this is an arbitrary user-defined secret (default type).
stringData:                     # Allows us to input the secret as plain text; Kubernetes will encode it to base64 automatically.
  DB_PASSWORD: 'tRuck-Tr4ck-2024' # The actual database password.
```

---

### 2.3 The Database layer: `03-postgres.yaml`

This file deploys the PostgreSQL database and an internal networking Service to allow the Flask app to talk to it.

```yaml
apiVersion: apps/v1
kind: Deployment                # A Deployment manages a set of identical Pods (ReplicaSet).
metadata:
  name: trackpoint-postgres
  namespace: trackpoint
spec:
  replicas: 1                   # We want exactly one Postgres database pod running.
  selector:
    matchLabels:                # Tells the Deployment how to find the Pods it manages.
      app: trackpoint-postgres  # It looks for Pods with this label.
  template:                     # The blueprint for the Pods the Deployment will create.
    metadata:
      labels:
        app: trackpoint-postgres # Attaches this label to the Pod (matches the selector above).
    spec:
      containers:
      - name: postgres          # The name of the container running inside the pod.
        image: postgres:15      # The Docker image to pull from Docker Hub.
        ports:
        - containerPort: 5432   # Documents that this container listens on port 5432.
        env:                    # Environment variables injected into the container at startup.
        - name: POSTGRES_DB     # The env var the official postgres image expects.
          valueFrom:
            configMapKeyRef:    # Pulls the value dynamically from our ConfigMap.
              name: trackpoint-db-config
              key: DB_NAME
        - name: POSTGRES_PASSWORD # The env var for the database password.
          valueFrom:
            secretKeyRef:       # Pulls the value dynamically from our Secret.
              name: trackpoint-db-secret
              key: DB_PASSWORD
        volumeMounts:           # Tells the container where to mount the storage volume.
        - name: pg-data
          mountPath: /var/lib/postgresql/data
      volumes:                  # Defines the storage volume for the Pod.
      - name: pg-data
        emptyDir: {}            # Creates temporary storage that is erased if the Pod is deleted. (Note: Use PersistentVolumes for production).
---
apiVersion: v1
kind: Service                   # Provides a stable network endpoint for the Postgres Pods.
metadata:
  name: trackpoint-postgres     # This exact name becomes the DNS hostname (e.g., trackpoint-postgres).
  namespace: trackpoint
spec:
  selector:                     # Routes traffic to any Pod carrying this label.
    app: trackpoint-postgres
  ports:
  - port: 5432                  # The port the Service exposes.
    targetPort: 5432            # The port the Service forwards traffic to on the target Pods.
# Note: Because we didn't specify 'type: LoadBalancer' or 'type: NodePort', it defaults to 'ClusterIP', meaning this DB is only accessible from INSIDE the cluster.
```

---

### 2.4 The Application layer: `04-flask-app.yaml`

This is the most advanced file, introducing multiple resilience features like Init Containers, Probes, Lifecycle Hooks, and Sidecars.

```yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: trackpoint-flask
  namespace: trackpoint
spec:
  replicas: 2                   # We want 2 copies of our Flask app running for High Availability.
  selector:
    matchLabels:
      app: trackpoint-flask
  template:
    metadata:
      labels:
        app: trackpoint-flask
    spec:
      terminationGracePeriodSeconds: 30 # Gives the pod 30 seconds to finish serving existing requests before it is forcibly killed during a scale-down or update.
      
      initContainers:           # Containers that MUST run and exit successfully BEFORE the main containers start.
      - name: wait-for-postgres # Solves a race condition: prevents Flask from crashing if Postgres is slow to start.
        image: busybox:1.36
        command:
        - sh
        - -c
        - >
          until nslookup trackpoint-postgres.trackpoint.svc.cluster.local &&
          nc -z trackpoint-postgres 5432; do
            echo "waiting for postgres DNS and port...";
            sleep 2;
          done                  # This loop continuously pings the Postgres DNS until it responds, ensuring the DB is fully ready.

      containers:               # The main containers running our application.
      - name: flask
        image: northfield-dana/appk8stutorial:1.0 # The Docker image of our Flask application.
        ports:
        - containerPort: 5000
        envFrom:                # Injects ALL key-value pairs from the ConfigMap as environment variables.
        - configMapRef:
            name: trackpoint-db-config
        env:
        - name: DB_PASSWORD     # Explicitly injects the password from the Secret.
          valueFrom:
            secretKeyRef:
              name: trackpoint-db-secret
              key: DB_PASSWORD
        volumeMounts:
        - name: app-logs        # Mounts the shared volume to write logs.
          mountPath: /var/log/trackpoint
          
        # --- PROBES (Health Checks) ---
        readinessProbe:         # Asks: "Should this pod receive web traffic right now?"
          httpGet:
            path: /health       # Hits the /health endpoint of the Flask app.
            port: 5000
          initialDelaySeconds: 5 # Waits 5 seconds before checking the first time.
          periodSeconds: 10      # Checks every 10 seconds. If it fails, the pod is temporarily removed from the load balancer.
          
        livenessProbe:          # Asks: "Is this container deadlocked or frozen?"
          httpGet:
            path: /health
            port: 5000
          initialDelaySeconds: 15
          periodSeconds: 20
          failureThreshold: 3    # If it fails 3 times, Kubernetes forcefully restarts the container.
          
        startupProbe:           # Asks: "Has the application finished its initial startup sequence?"
          httpGet:
            path: /health
            port: 5000
          failureThreshold: 30
          periodSeconds: 2       # Gives slow-starting applications up to 60 seconds (30 * 2s) to boot up before the Liveness probe is allowed to kill it.

        # --- LIFECYCLE HOOKS ---
        lifecycle:
          preStop:              # Executes a command immediately before the container receives a shutdown signal (SIGTERM).
            exec:
              command: ["sh", "-c", "sleep 5"] # Adds a 5-second delay. This gives Kubernetes time to update the network rules to stop sending new traffic to this dying pod, preventing dropped user requests.

      # --- SIDECAR CONTAINER ---
      - name: log-shipper       # A secondary container running alongside the Flask container in the same Pod.
        image: busybox:1.36
        command: ["sh", "-c", "tail -F /var/log/trackpoint/access.log"] # Tails the logs generated by Flask.
        volumeMounts:
        - name: app-logs        # Mounts the EXACT SAME volume as the Flask container, allowing them to share files (logs).
          mountPath: /var/log/trackpoint

      volumes:                  # Defines the shared volume for the Pod.
      - name: app-logs
        emptyDir: {}            # A temporary directory shared between both the `flask` and `log-shipper` containers.

---
apiVersion: v1
kind: Service                   # Provides a stable network endpoint for the Flask app.
metadata:
  name: trackpoint-flask
  namespace: trackpoint
spec:
  type: ClusterIP               # Internal cluster load balancer (defaults to ClusterIP).
  selector:
    app: trackpoint-flask       # The Service watches for Pods with this label and routes traffic to them (if they pass their Readiness Probe).
  ports:
  - port: 80                    # The port the Service listens on.
    targetPort: 5000            # The port it sends traffic to on the Flask Pods.
```
