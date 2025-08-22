###################################################
# Enter temp variables here
###################################################

VCENTER_VERSION=8
VCENTER_HOSTNAME="vc-l-01a.corp.local"
DEPLOYMENT_TYPE="NSX"
#DEPLOYMENT_TYPE="VDS"

# DNS_SERVERS, NTP_SERVERS and DNS_SEARCHDOMAINS are comma-separated lists
DNS_SERVERS="10.0.0.1,10.0.0.2"
NTP_SERVERS="ntp1.corp.local,ntp2.corp.local"
DNS_SEARCHDOMAINS="corp.local"

K8S_SUP_ZONE1="vsphere-zone-1"
K8S_SUP_ZONE2="vsphere-zone-2"
K8S_SUP_ZONE3="vsphere-zone-3"

LOGIN_BANNER="You're logging into a multi-az Supervisor"
SUPERVISOR_NAME="sup-0"
MGMT_STARTING_IP="10.1.0.1"
MGMT_GATEWAY_CIDR="10.1.0.254/24"

# AVI_CLOUD='domain-c99'
# AVI_HOSTNAME='10.0.0.20'
# AVI_USERNAME=admin
# AVI_PASSWORD='VMware123!VMware123!'

NSX_EDGE_CLUSTER_NAME="edge-cluster-0"
NSX_T0_GATEWAY="t0-gateway"
NSX_DVS_NAME="zone-1-vds"

NSX_INGRESS_CIDR="172.31.254.0/24"
NSX_EGRESS_CIDR="172.31.255.0/24"
NSX_NAMESPACE_CIDR="100.66.0.0/22"
NSX_SERVICE_CIDR="100.66.4.0/23"
NSX_NAMESPACE_SUBNET_PREFIX="28"

K8S_CONTENT_LIBRARY="vks"
K8S_STORAGE_POLICY="VKS_zonal"
K8S_MGMT_PORTGROUP1="zone-1-mgmt-pg"
K8S_MGMT_PORTGROUP2="zone-2-mgmt-pg"
K8S_MGMT_PORTGROUP3="zone-3-mgmt-pg"
# K8S_WKD0_PORTGROUP='Workload0-VDS-PG' #NOT NEEDED FOR NSX

###################################################
