"""
CB hmi.py
"""

from minicps.devices import HMI
from utils import STATE, PLC_ADDR
from utils import HMI_PROTOCOL, HMI_DATA, HMI_ADDR

import time
import logging
import subprocess
import os
import random
import uuid
import json


# interlocks to plc
MOTOR = ('MOTOR', 1)  # to be received from PLC
SENSOR_TEMP = ('SENSOR-TEMPERATURE', 1)  # to be received from PLC
MOTOR_HMI = ('MOTOR-HMI', 1)  # to be sent to PLC

MESSAGE_ID = 1
base_path = "/home/twin/hyperledger-fabric/fabric-samples/test-network"

container_ip = 'localhost'

def send_to_hyperfabric(msg):
	os.environ['FABRIC_CFG_PATH'] = '/home/twin/hyperledger-fabric/fabric-samples/config/'
	os.environ['CORE_PEER_TLS_ENABLED'] = 'true'
	os.environ['CORE_PEER_LOCALMSPID'] = 'Org1MSP'
	os.environ['CORE_PEER_TLS_ROOTCERT_FILE'] = '/home/twin/hyperledger-fabric/fabric-samples/test-network/organizations/peerOrganizations/org1.example.com/peers/peer0.org1.example.com/tls/ca.crt'
	os.environ['CORE_PEER_MSPCONFIGPATH'] = '/opt/gopath/src/github.com/hyperledger/fabric/peer/organizations/peerOrganizations/org1.example.com/msp'
	os.environ['CORE_PEER_ADDRESS'] = "{}:7051".format(container_ip)
	global MESSAGE_ID
	print "HERE"
	
	asset_id = "asset{}".format(MESSAGE_ID)
	MESSAGE_ID += 1
	
	cmd = [
	"docker", "exec",
	"-e", "CORE_PEER_LOCALMSPID=Org1MSP", 
	"-e", "CORE_PEER_MSPCONFIGPATH=/opt/gopath/src/github.com/hyperledger/fabric/peer/organizations/peerOrganizations/org1.example.com/msp",
	"cli", "peer", "chaincode", "invoke",
	"-o", "{}:7050".format(container_ip),
	"--ordererTLSHostnameOverride", "orderer.example.com",
	"--tls",
	"--cafile", base_path + "/organizations/ordererOrganizations/example.com/orderers/orderer.example.com/msp/tlscacerts/tlsca.example.com-cert.pem",
	"-C", "mychannel",
	"-n", "basic",
	"--peerAddresses", "{}:7051".format(container_ip),
	"--tlsRootCertFiles", base_path + "/organizations/peerOrganizations/org1.example.com/peers/peer0.org1.example.com/tls/ca.crt",
	"--peerAddresses", "{}:9051".format(container_ip),
	"--tlsRootCertFiles", base_path + "/organizations/peerOrganizations/org2.example.com/peers/peer0.org2.example.com/tls/ca.crt",
	"-c", '{{"function":"CreateAsset","Args":["{}","{}","10","HMI","100"]}}'.format(MESSAGE_ID, msg)
	]
	
	print "Running:", " ".join(cmd)
	try:
		output = subprocess.check_output(cmd, stderr=subprocess.STDOUT)
		print "Added transaction to hyperledger"
	except subprocess.CalledProcessError as e:
		print "Error invoking chaincode:\n{}".format(e.output)

OUT_DIR = '/home/twin/transactions'

def write_to_file(payload):
    if not os.path.exists(OUT_DIR):
        os.makedirs(OUT_DIR)
    tx_id = str(uuid.uuid4())
    path = os.path.join(OUT_DIR, '%s.json' % tx_id)
    print path
    with open(path, 'w') as f:
        json.dump(payload, f)
    os.chmod(path, 0o777)
    print 'Wrote transaction %s' % tx_id


class CBHMI(HMI):

    def main_loop(self, sleep=20):
        """hmi main loop:
            - read data of CB motor from PLC (temperature, velocity)
            - alter velocity
        """
        print 'DEBUG: CB HMI enters main_loop.'
        print
        # close to BSD-syslog format (RFC 3164)
        # e.g. <133> Feb 25 14:09:07 webserver syslogd: restart PRI <Facility*8+Severity>, HEADER (timestamp host), MSG
        logging.basicConfig(filename='logs/hmi.log',
                            format='%(levelname)s %(asctime)s ' + HMI_ADDR + ' %(funcName)s %(message)s',
                            datefmt='%m/%d/%Y %H:%M:%S', level=logging.DEBUG)

        while True:
            velocity = float(self.receive(MOTOR, PLC_ADDR))
            temperature = float(self.receive(SENSOR_TEMP, PLC_ADDR))
            try:
                change = random.randint(-10, 11)
                new_velocity = velocity + change

                #if user_input == 1:  # read temperature
                logging.info('Read temperature: %f.' % temperature)
                #    print "DEBUG pressed 1 (read temperature)"
                print "Current temperature of motor: ", temperature, " degree celsius"

                #elif user_input == 2:  # read velocity
                logging.info('Read velocity: %f.' % velocity)
                #    print "DEBUG pressed 2 (read velocity)"
                print "Current velocity of motor: ", velocity, " m/s"

                #elif user_input == 3:  # change velocity or stop motor
                #print "DEBUG pressed 3 (change velocity or stop motor) \n Current velocity of motor: ", velocity, " m/s"
                #new_velocity = float(raw_input("Please enter the desired velocity of the motor (0 for stop): "))
                try:
                        logging.info('Sent new velocity to PLC (%s): %f.' % (PLC_ADDR, new_velocity))
                        self.send(MOTOR_HMI, new_velocity, PLC_ADDR)
			#send_to_hyperfabric(new_velocity)
			payload = {'temperature': temperature, 'velocity': new_velocity}
			write_to_file(payload)
                        print 'Changed velocity from %f to %f' % (velocity, new_velocity)
                except (RuntimeError, TypeError, NameError):
                        logging.warning('New velocity (%f) could not be sent to PLC (%s).' % (new_velocity, PLC_ADDR))


            except ValueError:
                print("Oops! That was no valid number. Please try again...")

        time.sleep(sleep)


if __name__ == "__main__":
    hmi = CBHMI(
        name='hmi',
        state=STATE,
        protocol=HMI_PROTOCOL,
        memory=HMI_DATA,
        disk=HMI_DATA)
