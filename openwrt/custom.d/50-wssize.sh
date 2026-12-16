# Селективный queue для YouTube WS: wssize ставит окно 1, а компенсация окна
# должна видеть поток дольше первых пакетов, иначе окно срывается. Поток с SYN,
# переписанным на window=1, держим в nfqueue целиком.
# ct mark: 0x02000000 - SYN прошёл классификатор, 0x01000000 - SYN с window=1.
# https://github.com/Flowseal/zapret-discord-youtube/discussions/19421
# shortcut: только ipv4 и tcp 443, ipv6 и остальное идут стандартным перехватом.
# iptables-вариант ловит SYN с window=1 в nat POSTROUTING и метит conntrack:
# это позволяет держать в очереди только WS-потоки, а не весь tcp 443.

z2_wssize_ipt_comp_rule()
{
  local f4="-p tcp --dport 443 -m connmark --mark 0x01000000/0x01000000"
  filter_apply_ipset_target4 f4
  echo "$(ipt_mark_filter) -m mark ! --mark $DESYNC_MARK/$DESYNC_MARK $f4 $IPSET_EXCLUDE dst -j NFQUEUE --queue-num $QNUM --queue-bypass"
}

zapret_custom_firewall()
{
  local add="$1"
  local comp detect

  if [ "$add" = 1 ]; then
    [ "$NFQWS2_ENABLE" = 1 ] || return 0
    [ "$YOUTUBE_WS_MODE" = disabled ] && return 0
    [ "$DISABLE_IPV4" != 1 ] || return 0
  fi

  comp="$(z2_wssize_ipt_comp_rule)"
  detect="-p tcp --dport 443 --syn -m u32 --u32 0>>22&0x3c@12&0xffff=0x1 -j CONNMARK --or-mark 0x01000000"

  ipt_add_del "$add" POSTROUTING -t mangle $comp
  ipt_add_del "$add" POSTROUTING -t nat $detect
}

z2_wssize_delete_commands()
{
  local chain
  for chain in postnat flow_offload_zapret; do
    nft -a list chain inet "$ZAPRET_NFT_TABLE" "$chain" 2>/dev/null |
      awk -v t="$ZAPRET_NFT_TABLE" -v c="$chain" '
        /comment "wssize-selective:/ && /# handle [0-9]+$/ {
          print "delete rule inet " t " " c " handle " $NF
        }'
  done
  if nft list table inet z2_wssize_selective >/dev/null 2>&1; then
    printf '%s\n' 'delete table inet z2_wssize_selective'
  fi
}

zapret_custom_firewall_nft()
{
  local rules check_rc
  [ "$NFQWS2_ENABLE" = 1 ] || return 0
  # при выключенном WS не создаём таблицу и не держим очередь
  [ "$YOUTUBE_WS_MODE" = disabled ] && return 0

  # селективные правила завязаны на postnat, иначе только полный queue
  if ! is_postnat; then
    logger -t zapret2 'wssize-selective: POSTNAT required; using full TCP443 queue fallback'
    nft_apply_nfqws_in_out tcp 443 keepalive "$NFQWS2_TCP_PKT_IN"
    return
  fi

  rules="$(mktemp /tmp/z2-wssize-nft.XXXXXX)" || return 1
  z2_wssize_delete_commands > "$rules"
  cat >> "$rules" <<EOF
table inet z2_wssize_selective {
chain after_queue {
type filter hook postrouting priority 102; policy accept;
meta nfproto ipv4 meta mark & $DESYNC_MARK == 0 meta mark & $DESYNC_MARK_POSTNAT != 0 tcp dport 443 tcp flags & (syn | ack) == syn counter ct mark set (ct mark & 0xfeffffff) | 0x02000000 comment "wssize-selective:syn-seen"
meta nfproto ipv4 meta mark & $DESYNC_MARK == 0 meta mark & $DESYNC_MARK_POSTNAT != 0 tcp dport 443 tcp flags & (syn | ack) == syn tcp window 1 tcp option window count 1 counter ct mark set ct mark | 0x01000000 comment "wssize-selective:syn-comp"
}
}
insert rule inet $ZAPRET_NFT_TABLE postnat meta nfproto ipv4 tcp dport 443 ct mark & 0x01000000 != 0 meta mark set meta mark | $DESYNC_MARK_POSTNAT ct mark set ct mark | $DESYNC_MARK counter queue flags bypass to $QNUM comment "wssize-selective:queue-comp"
insert rule inet $ZAPRET_NFT_TABLE postnat meta nfproto ipv4 tcp dport 443 ct mark & 0x02000000 == 0 meta mark set meta mark | $DESYNC_MARK_POSTNAT ct mark set ct mark | $DESYNC_MARK counter queue flags bypass to $QNUM comment "wssize-selective:queue-legacy"
insert rule inet $ZAPRET_NFT_TABLE flow_offload_zapret meta nfproto ipv4 tcp dport 443 ct mark & 0x01000000 != 0 counter return comment "wssize-selective:keep-comp"
insert rule inet $ZAPRET_NFT_TABLE flow_offload_zapret meta nfproto ipv4 tcp dport 443 ct mark & 0x02000000 == 0 counter return comment "wssize-selective:keep-legacy"
EOF

  if [ "${Z2_WSSIZE_CHECK_ONLY:-0}" = 1 ]; then
    nft --check --file "$rules"
    check_rc=$?
    rm -f "$rules"
    return "$check_rc"
  fi

  if ! nft --check --file "$rules" || ! nft --file "$rules"; then
    logger -t zapret2 'wssize-selective: install failed; using full TCP443 queue fallback'
    nft_apply_nfqws_in_out tcp 443 keepalive "$NFQWS2_TCP_PKT_IN"
  fi
  rm -f "$rules"
}

zapret_custom_firewall_nft_flush()
{
  # вызывается при stop, пока файл хука ещё на месте
  local rules
  rules="$(mktemp /tmp/z2-wssize-nft.XXXXXX)" || return 1
  z2_wssize_delete_commands > "$rules"
  if [ -s "$rules" ]; then nft --file "$rules"; fi
  rm -f "$rules"
}
