# Kubernetes Foundations: Architecture, Core Objects, Pod Lifecycle, and Service Discovery on EKS

## Project Description / Definition
This project focuses on migrating "TrackPoint"—a legacy fleet tracking Flask application—from a fragile, single-node EC2 setup to a resilient, highly available architecture on Amazon Elastic Kubernetes Service (EKS). The goal is to leverage Kubernetes' core objects and its reconciliation loop to create a self-healing application environment. 

## The Problem (Why We Did It)
Initially, TrackPoint ran as a single Flask process on one EC2 instance. The major drawback was a lack of reliability; if the application crashed or the instance failed, the tracking system went offline entirely until an engineer manually intervened to reboot it. This led to unacceptable downtime where dispatchers lost live visibility of the fleet. We needed a system that doesn't just run the code, but actively monitors it and automatically fixes it when reality deviates from the desired state.

## What We Did (Implementation Details)
We completely re-architected the deployment strategy using Kubernetes manifests, broken down into the following key implementations:

1. **Logical Isolation (Namespaces):** We created a dedicated `trackpoint` namespace to isolate our resources, prevent naming collisions, and protect the app from accidental deletions in shared cluster environments.
2. **Configuration Decoupling (ConfigMaps & Secrets):** Instead of hardcoding database credentials or connection strings into the container image, we used a `ConfigMap` for non-sensitive data (DB Host, Port, Name) and a base64-encoded `Secret` for the database password. These are injected into the pods as environment variables.
3. **Database Deployment:** We deployed PostgreSQL using a `Deployment` (1 replica) and an internal `ClusterIP` Service. This ensures the database is only accessible from within the cluster and provides a stable DNS name (`trackpoint-postgres`) for the Flask app to connect to, regardless of changing Pod IPs.
4. **Advanced Pod Lifecycle (Flask App):** The core of the project was making the Flask application robust:
   - **Init Containers:** We solved a startup race condition (Flask crashing if Postgres wasn't fully ready) by introducing an init container that uses `nslookup` and `nc` to pause the Flask startup until the database accepts connections.
   - **Probes (Health Checks):** We implemented `startup`, `readiness`, and `liveness` probes. This ensures traffic is only routed to the app when it's fully ready, prevents slow cold-starts from killing the pod prematurely, and automatically restarts deadlocked processes.
   - **Graceful Shutdown (Lifecycle Hooks):** We added a `preStop` hook to introduce a `sleep 5` delay during termination. This gives Kubernetes time to remove the pod from the load balancer rotation before the Flask process receives a `SIGTERM`, preventing dropped user requests during updates.
   - **Sidecar Containers:** We implemented a lightweight `busybox` sidecar container that shares a volume with the main Flask app to tail and ship access logs, proving the sidecar pattern without modifying the application code itself.

## The Outcome
TrackPoint is now fully managed by the Kubernetes reconciliation loop. If a worker node dies, the scheduler automatically places replacement Pods on healthy nodes. If the Flask container crashes, the kubelet restarts it locally. Deployment rollouts happen seamlessly without dropping dispatcher requests, and the application waits patiently for its dependencies rather than getting stuck in a crash loop. We achieved a self-healing, zero-downtime architecture.

## Learning Reflection
Through this project, I gained a deep practical understanding of the Kubernetes reconciliation loop—how the Control Plane (API Server, Scheduler, Controller Manager) constantly works to match the real-world state of worker nodes to the desired state stored in etcd. 

Key challenges overcome included:
- **Race Conditions:** Realizing that Kubernetes doesn't inherently order dependency startups. I learned how to use Init Containers to enforce startup sequencing.
- **Traffic Routing and Endpoints:** Understanding the exact relationship between Services, label selectors, and Endpoints. I learned that a Pod must pass its Readiness Probe to be added to the Endpoints list, which is crucial for debugging "Connection Refused" issues.
- **Graceful Termination:** Realizing that pod deletion and endpoint removal happen asynchronously. Adding a `preStop` hook was a major learning moment in understanding how to achieve true zero-downtime deployments.
- **Internal DNS:** Seeing firsthand how CoreDNS provides service discovery across namespaces without needing hardcoded IP addresses.

## Applying the Manifests
To deploy the application to your cluster, apply the files in numerical order:
```bash
kubectl apply -f 01-namespace.yaml
kubectl apply -f 02-config-and-secret.yaml
kubectl apply -f 03-postgres.yaml
kubectl apply -f 04-flask-app.yaml
```
