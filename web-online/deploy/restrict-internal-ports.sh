#!/bin/sh
set -eu
# Limit only the two new listeners; preserve existing services and chain policy.
iptables -C DOCKER-USER -p tcp -m conntrack --ctdir ORIGINAL --ctorigdst 192.168.0.57 --ctorigdstport 9980 ! -s 192.168.0.221 -j REJECT 2>/dev/null || \
iptables -I DOCKER-USER 1 -p tcp -m conntrack --ctdir ORIGINAL --ctorigdst 192.168.0.57 --ctorigdstport 9980 ! -s 192.168.0.221 -j REJECT
iptables -C INPUT -d 192.168.0.57 -p tcp --dport 18080 ! -s 192.168.0.221 -j REJECT 2>/dev/null || \
iptables -I INPUT 1 -d 192.168.0.57 -p tcp --dport 18080 ! -s 192.168.0.221 -j REJECT
