# TrackPoint Migration to EKS

This project contains the Kubernetes manifests to migrate the TrackPoint Flask application to Amazon EKS, introducing resilience, proper configuration management, and service discovery.

## Applying the Manifests

To deploy the application to your cluster, apply the files in numerical order:

```bash
# 1. Create the dedicated namespace
kubectl apply -f 01-namespace.yaml

# 2. Create the ConfigMap and Secret for database credentials
kubectl apply -f 02-config-and-secret.yaml

# 3. Deploy the Postgres Database and its internal Service
kubectl apply -f 03-postgres.yaml

# 4. Deploy the Flask application and its internal Service
kubectl apply -f 04-flask-app.yaml
```

## Viewing the application

```bash
# Verify the pods are running
kubectl get pods -n trackpoint -w

# Check the endpoints for the flask service
kubectl get endpoints trackpoint-flask -n trackpoint

# Test the application by port-forwarding to a pod directly, or port-forwarding the service
kubectl port-forward svc/trackpoint-flask 8080:80 -n trackpoint
# You can now access the app at http://localhost:8080/
```
