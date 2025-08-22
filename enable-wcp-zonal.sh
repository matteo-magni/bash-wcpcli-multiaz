#!/bin/bash

# source environment file
. $(dirname $0)/env.sh

WORKDIR=$(mktemp -d)
trap "rm -rf $WORKDIR" EXIT

HEADER_CONTENTTYPE="Content-Type: application/json"

content_library_json() {
    cat <<EOF
{
    "name": "${K8S_CONTENT_LIBRARY}"
}
EOF
}

subnet_host_count() {
    # argument is the subnet in cidr format
    mask=$(cut -d/ -f2 <<<$1)
    echo $((2 ** (32-${mask})))
}

export SUPERVISOR_NAME
export MGMT_STARTING_IP
export MGMT_GATEWAY_CIDR
export NSX_T0_GATEWAY
export NSX_NAMESPACE_SUBNET_PREFIX

export DNS_SEARCHDOMAINS_JSON=$(tr , '\n' <<<$DNS_SEARCHDOMAINS | jq -cnR '[inputs|ltrimstr(" ")|rtrimstr(" ")]')
export DNS_SERVERS_JSON=$(tr , '\n' <<<$DNS_SERVERS | jq -cnR '[inputs|ltrimstr(" ")|rtrimstr(" ")]')
export NTP_SERVERS_JSON=$(tr , '\n' <<<$NTP_SERVERS | jq -cnR '[inputs|ltrimstr(" ")|rtrimstr(" ")]')

if [ ${DEPLOYMENT_TYPE} == "VDS" ]
then
    ZONAL_FILE=sample-zonal-vds-80u3.json
else
    ZONAL_FILE=sample-zonal-nsx-80u3.json
fi

################################################
# Get NSXALB CA CERT
###############################################
if [ ${DEPLOYMENT_TYPE} == "VDS" ]
then
        echo "Getting NSX ALB CA Certificate for  ${AVI_HOSTNAME} ..."
        openssl s_client -showcerts -connect ${AVI_HOSTNAME}:443  </dev/null 2>/dev/null|sed -ne '/-----BEGIN CERTIFICATE-----/,/-----END CERTIFICATE-----/p' > ${WORKDIR}/temp_avi-ca.cert
        if [ ! -s ${WORKDIR}/temp_avi-ca.cert ]
        then
                echo "Error: Could not connect to the NSX ALB endpoint. Please validate!!"
                exit 1
        fi
        export AVI_CACERT=$(jq -sR . ${WORKDIR}/temp_avi-ca.cert)
fi

################################################
# Login to VCenter and get Session ID
###############################################
echo "Connecting to vCenter ${VCENTER_HOSTNAME}"
[ -z "${VCENTER_USERNAME}" ] && echo -n "Username: " && read VCENTER_USERNAME
[ -z "${VCENTER_PASSWORD}" ] && echo -n "Password: " && read -s VCENTER_PASSWORD
SESSION_ID=$(curl -sk -X POST https://${VCENTER_HOSTNAME}/api/session --user ${VCENTER_USERNAME}:${VCENTER_PASSWORD} | jq -r .)
if [ -z "${SESSION_ID}" ]
then
    echo "Error: Could not connect to the VCenter. Please validate!!"
    exit 1
fi

echo
echo
echo "Successfully authenticated to vCenter ${VCENTER_HOSTNAME}"
echo
HEADER_SESSIONID="vmware-api-session-id: ${SESSION_ID}"

################################################
# Get zone details from vCenter
###############################################
echo "Searching for Zones ${K8S_SUP_ZONE1}, ${K8S_SUP_ZONE2}, ${K8S_SUP_ZONE3} ..."
response=$(curl -ks --write-out "%{http_code}" -X GET -H "${HEADER_SESSIONID}" -H "${HEADER_CONTENTTYPE}" https://${VCENTER_HOSTNAME}/api/vcenter/consumption-domains/zones --output ${WORKDIR}/temp_zones.json)
if [[ "${response}" -ne 200 ]] ; then
    echo "Error: Could not fetch zones. Please validate!!"
    exit 1
fi

export TKGZone1=$(jq -r --arg K8S_SUP_ZONE1 "$K8S_SUP_ZONE1" '.items[]|select(.zone == $K8S_SUP_ZONE1).zone' ${WORKDIR}/temp_zones.json)
if [ -z "${TKGZone1}" ]
then
    echo "Error: Could not fetch zone - ${K8S_SUP_ZONE1} . Please validate!!"
    exit 1
fi
export TKGZone2=$(jq -r --arg K8S_SUP_ZONE2 "$K8S_SUP_ZONE2" '.items[]|select(.zone == $K8S_SUP_ZONE2).zone' ${WORKDIR}/temp_zones.json)
if [ -z "${TKGZone2}" ]
then
    echo "Error: Could not fetch zone - ${K8S_SUP_ZONE2} . Please validate!!"
    exit 1
fi
export TKGZone3=$(jq -r --arg K8S_SUP_ZONE3 "$K8S_SUP_ZONE3" '.items[]|select(.zone == $K8S_SUP_ZONE3).zone' ${WORKDIR}/temp_zones.json)
if [ -z "${TKGZone3}" ]
then
    echo "Error: Could not fetch zone - ${K8S_SUP_ZONE3} . Please validate!!"
    exit 1
fi

################################################
# Get contentlibrary details from vCenter
###############################################

echo "Searching for Content Library ${K8S_CONTENT_LIBRARY} ..."
response=$(curl -ks --write-out "%{http_code}" -X POST -H "${HEADER_SESSIONID}" -H "${HEADER_CONTENTTYPE}" -d "$(content_library_json)" https://${VCENTER_HOSTNAME}/api/content/library?action=find --output ${WORKDIR}/temp_contentlib.json)
if [[ "${response}" -ne 200 ]] ; then
    echo "Error: Could not fetch content library. Please validate!!"
    exit 1
fi

export TKGContentLibrary=$(jq -r '.[]' ${WORKDIR}/temp_contentlib.json)
if [ -z "${TKGContentLibrary}" ]
then
    echo "Error: Could not fetch content library - ${K8S_CONTENT_LIBRARY} . Please validate!!"
    exit 1
fi

################################################
# Get storage policy details from vCenter
###############################################
echo "Searching for Storage Policy ${K8S_STORAGE_POLICY} ..."
response=$(curl -ks --write-out "%{http_code}" -X GET  -H "${HEADER_SESSIONID}" -H "${HEADER_CONTENTTYPE}" https://${VCENTER_HOSTNAME}/api/vcenter/storage/policies --output ${WORKDIR}/temp_storagepolicies.json)
if [[ "${response}" -ne 200 ]] ; then
    echo "Error: Could not fetch storage policy. Please validate!!"
    exit 1
fi

export TKGStoragePolicy=$(jq -r --arg K8S_STORAGE_POLICY "$K8S_STORAGE_POLICY" '.[]| select(.name == $K8S_STORAGE_POLICY)|.policy' ${WORKDIR}/temp_storagepolicies.json)
#export TKGStoragePolicy=$(jq -r --arg K8S_STORAGE_POLICY "$K8S_STORAGE_POLICY" '.[]| select(.name|contains($K8S_STORAGE_POLICY))|.policy' ${WORKDIR}/temp_storagepolicies.json)
if [ -z "${TKGStoragePolicy}" ]
then
    echo "Error: Could not fetch storage policy - ${K8S_STORAGE_POLICY} . Please validate!!"
    exit 1
fi

################################################
# Get network details from vCenter
###############################################
echo "Searching for Network portgroups ${K8S_MGMT_PORTGROUP1}, ${K8S_MGMT_PORTGROUP2}, ${K8S_MGMT_PORTGROUP3} ..."

query="names=${K8S_MGMT_PORTGROUP1}&names=${K8S_MGMT_PORTGROUP2}&names=${K8S_MGMT_PORTGROUP3}"
[[ $K8S_WKD0_PORTGROUP != "" ]] & query="${query}&names=${K8S_WKD0_PORTGROUP}"

response=$(curl -ks --write-out "%{http_code}" -X GET  -H "${HEADER_SESSIONID}" -H "${HEADER_CONTENTTYPE}" https://${VCENTER_HOSTNAME}/api/vcenter/network?${query} --output ${WORKDIR}/temp_networkportgroups.json)
if [[ "${response}" -ne 200 ]] ; then
  echo "Error: Could not fetch network details. Please validate!!"
  exit 1
fi

export TKGMgmtNetwork1=$(jq -r --arg K8S_MGMT_PORTGROUP1 "$K8S_MGMT_PORTGROUP1" '.[]| select(.name == $K8S_MGMT_PORTGROUP1)|.network' ${WORKDIR}/temp_networkportgroups.json)
export TKGMgmtNetwork2=$(jq -r --arg K8S_MGMT_PORTGROUP2 "$K8S_MGMT_PORTGROUP2" '.[]| select(.name == $K8S_MGMT_PORTGROUP2)|.network' ${WORKDIR}/temp_networkportgroups.json)
export TKGMgmtNetwork3=$(jq -r --arg K8S_MGMT_PORTGROUP3 "$K8S_MGMT_PORTGROUP3" '.[]| select(.name == $K8S_MGMT_PORTGROUP3)|.network' ${WORKDIR}/temp_networkportgroups.json)
export TKGWorkload0Network=$(jq -r --arg K8S_WKD0_PORTGROUP "$K8S_WKD0_PORTGROUP" '.[]| select(.name == $K8S_WKD0_PORTGROUP)|.network' ${WORKDIR}/temp_networkportgroups.json)

if [ -z "${TKGMgmtNetwork1}" ]
then
    echo "Error: Could not fetch portgroup - ${K8S_MGMT_PORTGROUP1} . Please validate!!"
    exit 1
fi
if [ -z "${TKGMgmtNetwork2}" ]
then
    echo "Error: Could not fetch portgroup - ${K8S_MGMT_PORTGROUP2} . Please validate!!"
    exit 1
fi
if [ -z "${TKGMgmtNetwork3}" ]
then
    echo "Error: Could not fetch portgroup - ${K8S_MGMT_PORTGROUP3} . Please validate!!"
    exit 1
fi

################################################
# Get compatible VDS switch from vCenter
###############################################
if [ ${DEPLOYMENT_TYPE} == "NSX" ]
then
    echo "Searching for NSX VDS ${NSX_DVS_NAME} ..."
    query="zones=${K8S_SUP_ZONE1}&zones=${K8S_SUP_ZONE2}&zones=${K8S_SUP_ZONE3}"
    response=$(curl -ks --write-out "%{http_code}" -X POST -H "${HEADER_SESSIONID}" -H "${HEADER_CONTENTTYPE}" "https://${VCENTER_HOSTNAME}/api/vcenter/namespace-management/networks/nsx/distributed-switches?action=check_compatibility&${query}" --output ${WORKDIR}/temp_vds.json)
    if [[ "${response}" -ne 200 ]] ; then
        echo "Error: Could not fetch VDS details. Please validate!!"
        exit 1
    fi
    export NSX_DVS=$(jq -r --arg NSX_DVS_NAME "$NSX_DVS_NAME" '.[]| select(.name == $NSX_DVS_NAME)|.distributed_switch' ${WORKDIR}/temp_vds.json)
    if [ -z "${NSX_DVS}" ]
    then
        echo "Error: Could not fetch NSX compatible VDS ${NSX_DVS_NAME} . Please validate!!"
        exit 1
    fi

    echo "Searching for NSX edge cluster ${NSX_EDGE_CLUSTER_NAME} ..."
    response=$(curl -ks --write-out "%{http_code}" -X GET -H "${HEADER_SESSIONID}" -H "${HEADER_CONTENTTYPE}" https://${VCENTER_HOSTNAME}/api/vcenter/namespace-management/networks/nsx/edges?distributed_switch=$(sed 's/ /%20/g' <<<${NSX_DVS}) --output ${WORKDIR}/temp_edges.json)
    if [[ "${response}" -ne 200 ]] ; then
        echo "Error: Could not fetch edge clusters details. Please validate!!"
        exit 1
    fi
    export NSX_EDGE_CLUSTER_ID=$(jq -r --arg NSX_EDGE_CLUSTER_NAME "$NSX_EDGE_CLUSTER_NAME" '.[]| select(.name == $NSX_EDGE_CLUSTER_NAME)|.edge_cluster' ${WORKDIR}/temp_edges.json)
    if [ -z "${NSX_EDGE_CLUSTER_ID}" ]
    then
        echo "Error: Could not fetch NSX edge cluster ${NSX_EDGE_CLUSTER_NAME} . Please validate!!"
        exit 1
    fi

    export NSX_NAMESPACE_SUBNET=$(cut -d/ -f1 <<<$NSX_NAMESPACE_CIDR)
    export NSX_NAMESPACE_COUNT=$(subnet_host_count ${NSX_NAMESPACE_CIDR})

    export NSX_SERVICE_SUBNET=$(cut -d/ -f1 <<<$NSX_SERVICE_CIDR)
    export NSX_SERVICE_COUNT=$(subnet_host_count ${NSX_SERVICE_CIDR})

    export NSX_EGRESS_SUBNET=$(cut -d/ -f1 <<<$NSX_EGRESS_CIDR)
    export NSX_EGRESS_COUNT=$(subnet_host_count ${NSX_EGRESS_CIDR})

    export NSX_INGRESS_SUBNET=$(cut -d/ -f1 <<<$NSX_INGRESS_CIDR)
    export NSX_INGRESS_COUNT=$(subnet_host_count ${NSX_INGRESS_CIDR})
fi

################################################
# Get WORKLOAD Netwrok exist for VDS
###############################################
if [ ${DEPLOYMENT_TYPE} == "VDS" ]
then
    if [ -z "${TKGWorkload0Network}" ]
    then
        echo "Error: Could not fetch portgroup - ${K8S_WKD0_PORTGROUP} . Please validate!!"
        exit 1
    fi
fi

################################################
# Enable supervisor
###############################################
envsubst < ${ZONAL_FILE} > ${WORKDIR}/temp_final.json

echo
echo "Enabling Supervisor ..."
curl -ks -X POST -H "${HEADER_SESSIONID}" -H "${HEADER_CONTENTTYPE}" -d "@${WORKDIR}/temp_final.json" https://${VCENTER_HOSTNAME}/api/vcenter/namespace-management/supervisors?action=enable_on_zones

#TODO while configuring, keep checking for status of Supervisor until ready
