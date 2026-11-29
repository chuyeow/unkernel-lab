# Pure planner: {spec, fingerprint, keys, droplets, firewalls} -> [action].
# No I/O; droplet.sh gathers the input from the DigitalOcean API and carries
# out the actions. An existing droplet is never changed, only reported.
def norm_rules($k):
  map({protocol, ports: (.ports | tostring), addresses: ((.[$k].addresses // []) | sort)})
  | sort_by(.protocol, .ports);
def same_firewall($want; $have):
  ($want.inbound_rules | norm_rules("sources")) == ($have.inbound_rules | norm_rules("sources"))
  and ($want.outbound_rules | norm_rules("destinations")) == ($have.outbound_rules | norm_rules("destinations"))
  and (($want.tags // []) | sort) == (($have.tags // []) | sort);

.spec as $s
| .fingerprint as $fp
| (.droplets | map(select(.name == $s.droplet.name)) | first) as $d
| (.firewalls | map(select(.name == $s.firewall.name)) | first) as $fw
| [
    (if any(.keys[]; .fingerprint == $fp) then empty
     else {op: "create_key", name: $s.ssh_key.name} end),

    (if $d == null then
       {op: "create_droplet", billable: true, body: ($s.droplet + {ssh_keys: [$fp]})}
     else
       ( {field: "region", want: $s.droplet.region, have: $d.region.slug},
         {field: "size", want: $s.droplet.size, have: $d.size_slug},
         {field: "image", want: $s.droplet.image, have: $d.image.slug} )
       | select(.have != null and .have != .want)
       | {op: "drift"} + .
     end),

    (if $fw == null then {op: "create_firewall", body: $s.firewall}
     elif same_firewall($s.firewall; $fw) then empty
     else {op: "update_firewall", id: $fw.id, body: $s.firewall} end)
  ]
