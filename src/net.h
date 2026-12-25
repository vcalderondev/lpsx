/* Connections: Wi-Fi, Bluetooth controllers and a USB Ethernet adapter, run by
 * scripts/net.sh (everything from RAM, see that script). A worker thread runs the script's
 * commands one at a time so the UI never waits for them; the UI reads a copy of the state
 * that net_poll() refreshes once per frame. Settings: wifi, bluetooth, net_time (0/1). */
#ifndef LPSX_NET_H
#define LPSX_NET_H

#define NET_MAX_APS  32
#define NET_MAX_DEVS 16

enum { NET_CAP_UNKNOWN, NET_CAP_NO, NET_CAP_YES };
/* Wi-Fi and Ethernet states */
enum { NET_OFF, NET_NOADAPTER, NET_DOWN, NET_CONNECTING, NET_CONNECTED, NET_NOCABLE };
/* unattended pairing (net_pad_watch): searching, pairing ap_name, paired ap_name, that one failed
 * (the search goes on), the adapter does not answer */
enum { NET_AP_IDLE, NET_AP_SEARCHING, NET_AP_PAIRING, NET_AP_DONE, NET_AP_FAILED, NET_AP_NOADAPTER };

typedef struct { char ssid[64]; int signal, saved, connected; char sec[8]; } net_ap_t;
typedef struct { char mac[18], name[64], icon[24]; int paired, connected; } net_dev_t;   /* icon: BlueZ's, "input-gaming" ... */

typedef struct {
   int  wifi_cap, bt_cap, eth_cap, stock_kernel;
   int  wifi_on, wifi;                    /* setting; NET_* */
   char ssid[64], ip[20];
   int  rssi;                             /* dBm of the network Wi-Fi is connected to, 0 = unknown */
   int  eth;                              /* NET_* */
   char eth_ip[20];
   int  bt_on, bt;                        /* setting; NET_OFF / NET_NOADAPTER / NET_CONNECTED (on) */
   int  time_on, time_ok;
   char time_text[24];                    /* "2026-11-16 21:14" UTC, when set over NTP */
   int  naps, scanning;                   /* Wi-Fi networks of the last scan */
   net_ap_t aps[NET_MAX_APS];
   double scan_age;                       /* now_s() of that scan */
   int  ndev, bt_scanning, paired, connected;
   net_dev_t dev[NET_MAX_DEVS];
   int  busy;                             /* a connect / pair is running */
   char pair_mac[18];                     /* the device being paired, from the press on it until it is done ("" none) */
   int  bt_present;                       /* a USB Bluetooth adapter is plugged in (even with Bluetooth off) */
   int  ap_state;                         /* NET_AP_*: pairing the first controller found, unattended */
   char ap_name[64];                      /* the controller being paired / just paired */
   int  gen;                              /* changes whenever something above changed */
} net_state_t;

void net_init(void);                      /* after settings: prepares the radio worker */
void net_start(void);                     /* after the dashboard is visible: capabilities and automatic bring-up */
int  net_supported(void);                 /* net.sh is installed: connections can work at all */
/* what the modules allow (docs/modules.md): a radio not allowed stays off, its switch kept */
enum { NET_ALLOW_WIFI, NET_ALLOW_BT, NET_ALLOW_ETH, NET_ALLOW_COUNT };
void net_allow(int what, int on);         /* before net_init too */
int  net_allowed(int what);
void net_status_watch(int on);            /* refresh the status every 10 s (the status bar) */
void net_poll(void);                      /* each frame: takes the worker's news */
const net_state_t *net_state(void);
const char *net_take_toast(void);         /* a tr key the worker wants shown, once */

/* what the UI is looking at: the status is refreshed every few seconds only then */
void net_watch(int connections_page, int wifi_card, int bt_card);

void net_wifi_set(int on);
void net_bt_set(int on);
void net_time_set(int on);
void net_wifi_scan(void);
void net_wifi_connect(const char *ssid, const char *password);   /* "" = open network */
void net_wifi_select(const char *ssid);   /* a saved network */
void net_wifi_forget(const char *ssid);
void net_bt_pair(const char *mac);        /* pair + trust + connect, or connect when paired */

void net_bt_remove(const char *mac);
/* no controller is connected: look for a USB Bluetooth adapter every few seconds
 * (bt_present); with autopair, also pair the first game controller found in pairing mode,
 * with no question (only controllers: BlueZ's input-gaming class or a controller's name).
 * LPSX_FAKE_BT_ADAPTER=1 pretends an adapter is plugged in (psc-sim). */
void net_pad_watch(int no_pads, int autopair);

#endif
