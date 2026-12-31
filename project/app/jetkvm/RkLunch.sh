#!/bin/sh

source /oem/usr/share/jetkvm-lib.sh

rcS()
{
	for i in /oem/usr/etc/init.d/S??* ;do

		# Ignore dangling symlinks (if any).
		[ ! -f "$i" ] && continue

		case "$i" in
			*.sh)
				# Source shell script for speed.
				(
					trap - INT QUIT TSTP
					set start
					. $i
				)
				;;
			*)
				# No sh extension, so fork subprocess.
				$i start
				;;
		esac
	done

  # Also allow for init scripts in userdata
	for i in /userdata/init.d/S??* ;do

		# Ignore dangling symlinks (if any).
		[ ! -f "$i" ] && continue

		case "$i" in
			*.sh)
				# Source shell script for speed.
				(
					trap - INT QUIT TSTP
					set start
					. $i
				)
				;;
			*)
				# No sh extension, so fork subprocess.
				$i start
				;;
		esac
	done
}

check_linker()
{
        [ ! -L "$2" ] && ln -sf $1 $2
}

network_init()
{
	ifup lo
	ifconfig eth0 down
	set_up_mac_address | tee /dev/kmsg

	# ethaddr1=`ifconfig -a | grep "eth.*HWaddr" | awk '{print $5}'`

	# if [ -f /data/ethaddr.txt ]; then
	# 	ethaddr2=`cat /data/ethaddr.txt`
	# 	if [ $ethaddr1 == $ethaddr2 ]; then
	# 		echo "eth HWaddr cfg ok"
	# 	else
	# 		ifconfig eth0 down
	# 		ifconfig eth0 hw ether $ethaddr2
	# 	fi
	# else
	# 	echo $ethaddr1 > /data/ethaddr.txt
	# fi
  # Check valid hostname and set on dhcp req
  ifconfig eth0 up && (
      hostname=$(hostname 2>/dev/null)
      if echo "$hostname" | grep -Eq '^[a-zA-Z0-9]([a-zA-Z0-9\-]{0,61}[a-zA-Z0-9])?$'; then
          udhcpc -i eth0 -x hostname:"$hostname"
      else
          udhcpc -i eth0
      fi
  )
}

core_dump_init()
{
	# Core dumps contain process memory (session tokens, keys) and can fill
	# /userdata, so they are only written while developer mode is enabled.
	# Must run after /userdata is mounted; children inherit the limit.
	if [ -f /userdata/jetkvm/devmode.enable ]; then
		ulimit -c unlimited
		# No PID in the name: a new dump replaces the previous one
		echo "/data/core-%e" > /proc/sys/kernel/core_pattern
	else
		ulimit -c 0
		# Remove dumps left behind by earlier firmware versions
		rm -f /userdata/core-*
	fi
}

post_chk()
{
	#TODO: ensure /userdata mount done
	cnt=0
	while [ $cnt -lt 30 ];
	do
		cnt=$(( cnt + 1 ))
		if mount | grep -w userdata; then
			break
		fi
		sleep .1
	done

	core_dump_init

	# if ko exist, install ko first
	default_ko_dir=/ko
	if [ -f "/oem/usr/ko/insmod_ko.sh" ];then
		default_ko_dir=/oem/usr/ko
	fi
	if [ -f "$default_ko_dir/insmod_ko.sh" ];then
		cd $default_ko_dir && sh insmod_ko.sh && cd -
	fi

	# make busybox depmod happy
	modules_path="/lib/modules/$(uname -r)"
	if [ ! -d "/lib/modules" ]; then
		mkdir -p "/lib/modules"
	fi
	# create symlink if modules path does not exist
	if [ ! -e "$modules_path" ]; then
		ln -s "$default_ko_dir" "$modules_path"
	fi

	network_init &
	if [ -f "/userdata/jetkvm/jetkvm_app.update" ]; then
		mv -f /userdata/jetkvm/jetkvm_app.update /userdata/jetkvm/bin/jetkvm_app
	fi


	dropbear.sh &
	chmod +x /userdata/jetkvm/bin/jetkvm_app
	/userdata/jetkvm/bin/jetkvm_app > /userdata/jetkvm/last.log 2>&1 &

}

rcS

zram_init()
{
	# Small compressed swap as an out-of-memory reserve, not as extra RAM.
	[ -b /dev/zram0 ] || return 0
	echo 32M > /sys/block/zram0/disksize || return 0
	mkswap /dev/zram0 > /dev/null && swapon -p 100 /dev/zram0
	# Only swap under real memory pressure to keep video latency stable
	echo 10 > /proc/sys/vm/swappiness
	echo 0 > /proc/sys/vm/page-cluster
}

# echo 0 > /sys/devices/platform/rkcif-mipi-lvds/is_use_dummybuf

echo 1 > /proc/sys/vm/overcommit_memory

zram_init

post_chk &
