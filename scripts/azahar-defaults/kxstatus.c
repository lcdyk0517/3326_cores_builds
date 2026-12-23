// kxstatus - draw a status screen on bare KMS while a long job runs.
//
// azahar-dec.sh runs after EmulationStation has yielded the DRM master around
// its system() launch. At that point nothing scans out: the fbcon console is
// not visible and nothing is drawn, so a decryption that takes minutes shows a
// black screen. This tool takes the display over itself (drmSetMaster, one
// dumb buffer) and renders a small status page: the lines of a status file,
// a progress bar when one of the lines ends in "NN%", and a spinner otherwise.
//
// Usage: kxstatus <status-file>
// The file is re-read about twice a second. SIGTERM/SIGINT stop the screen and
// hand the display back (CRTC off, master dropped) for the next client.
//
// The panel is mounted turned (fbcon=rotate:3 on dArkOS), so the picture is
// composed in landscape 1280x720 and blitted rotated into the 720x1280 buffer.

#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>
#include <sys/mman.h>
#include <sys/select.h>
#include <sys/time.h>
#include <xf86drm.h>
#include <xf86drmMode.h>

#include "font16x32.h"

// Resolved from the display at startup: the panel mode (scanout buffer) and the
// picture rotation ArkOS mounts it with (console_detect -o). The canvas is the
// picture's own orientation, the scanout gets it turned.
static int LOGW = 1280, LOGH = 720;
static int PHYW = 720, PHYH = 1280;
static int s_rot = 270;

#define COLOR_BG 0xFF101820u
#define COLOR_TITLE 0xFFF0F0F0u
#define COLOR_TEXT 0xFFC8D0D8u
#define COLOR_DIM 0xFF6C7A88u
#define COLOR_BAR 0xFF3DA5D9u
#define COLOR_BAR_BG 0xFF243240u

static volatile sig_atomic_t s_stop = 0;
static void on_signal(int sig)
{
	(void)sig;
	s_stop = 1;
}

static uint32_t* s_canvas;

static void put_pixel(int x, int y, uint32_t col)
{
	if (x < 0 || y < 0 || x >= LOGW || y >= LOGH)
		return;
	s_canvas[(size_t)y * LOGW + x] = col;
}

static void fill_rect(int x, int y, int w, int h, uint32_t col)
{
	for (int j = 0; j < h; j++)
		for (int i = 0; i < w; i++)
			put_pixel(x + i, y + j, col);
}

static void draw_text(int x, int y, const char* s, uint32_t col)
{
	for (; *s; s++)
	{
		unsigned char c = (unsigned char)*s;
		if (c < 32 || c > 126)
			c = '?';
		const unsigned char* g = font16x32[c - 32];
		for (int gy = 0; gy < 32; gy++)
		{
			const unsigned m0 = g[gy * 2], m1 = g[gy * 2 + 1];
			for (int gx = 0; gx < 16; gx++)
			{
				const int on = (gx < 8) ? ((m0 >> (7 - gx)) & 1u) : ((m1 >> (15 - gx)) & 1u);
				if (on)
					put_pixel(x + gx, y + gy, col);
			}
		}
		x += 16;
	}
}

static int ReadPanelRotation()
{
	int deg = -1;
	FILE* f = popen("/usr/local/bin/console_detect -o 2>/dev/null", "r");
	if (!f)
		f = popen("/usr/bin/console_detect -o 2>/dev/null", "r");
	if (f)
	{
		char buf[16] = {};
		if (fgets(buf, sizeof(buf), f))
			deg = atoi(buf);
		pclose(f);
	}
	if (deg >= 0 && deg % 90 == 0 && deg < 360)
		return (deg / 90) * 90;

	FILE* c = fopen("/proc/cmdline", "r");
	if (c)
	{
		char buf[1024] = {};
		const size_t n = fread(buf, 1, sizeof(buf) - 1, c);
		fclose(c);
		const char* p = strstr(buf, "fbcon=rotate:");
		if (p && p[13] >= '0' && p[13] <= '3')
			return (p[13] - '0') * 90;
	}
	return 0;
}

static int s_fd = -1;
static drmModeRes* s_res;
static drmModeConnector* s_conn;
static drmModeCrtc* s_crtc;
static drmModeModeInfo s_mode;
static uint32_t s_fb[2], s_handle[2], s_pitch[2];
static uint64_t s_size[2];
static void* s_map[2];
static int s_cur;

static volatile int s_flip_done;
static void flip_handler(int fd, unsigned seq, unsigned tv_sec, unsigned tv_usec, void* data)
{
	(void)fd;
	(void)seq;
	(void)tv_sec;
	(void)tv_usec;
	(void)data;
	s_flip_done = 1;
}

static int drm_setup(void)
{
	s_fd = open("/dev/dri/card0", O_RDWR | O_CLOEXEC);
	if (s_fd < 0)
	{
		fprintf(stderr, "kxstatus: open card0: %s\n", strerror(errno));
		return -1;
	}

	// ES gives up the master just before the launcher runs; give it a moment in
	// case the hand-off and this startup race.
	int mastered = 0;
	for (int i = 0; i < 50; i++)
	{
		if (drmSetMaster(s_fd) == 0)
		{
			mastered = 1;
			break;
		}
		usleep(100000);
	}
	if (!mastered)
	{
		fprintf(stderr, "kxstatus: no DRM master: %s\n", strerror(errno));
		return -1;
	}

	s_res = drmModeGetResources(s_fd);
	if (!s_res)
	{
		fprintf(stderr, "kxstatus: no DRM resources\n");
		return -1;
	}

	for (int i = 0; i < s_res->count_connectors && !s_conn; i++)
	{
		drmModeConnector* conn = drmModeGetConnector(s_fd, s_res->connectors[i]);
		if (!conn)
			continue;
		if (conn->connection == DRM_MODE_CONNECTED && conn->count_modes > 0)
			s_conn = conn;
		else
			drmModeFreeConnector(conn);
	}
	if (!s_conn)
	{
		fprintf(stderr, "kxstatus: no connected display\n");
		return -1;
	}

	// Prefer the panel's own mode.
	s_mode = s_conn->modes[0];
	for (int i = 0; i < s_conn->count_modes; i++)
	{
		if (s_conn->modes[i].hdisplay == PHYW && s_conn->modes[i].vdisplay == PHYH)
		{
			s_mode = s_conn->modes[i];
			break;
		}
	}

	PHYW = s_mode.hdisplay;
	PHYH = s_mode.vdisplay;
	s_rot = ReadPanelRotation();
	if (s_rot == 90 || s_rot == 270)
	{
		LOGW = PHYH;
		LOGH = PHYW;
	}
	else
	{
		LOGW = PHYW;
		LOGH = PHYH;
	}
	s_canvas = (uint32_t*)calloc((size_t)LOGW * LOGH, sizeof(uint32_t));
	if (!s_canvas)
	{
		fprintf(stderr, "kxstatus: out of memory\n");
		return -1;
	}
	fprintf(stderr, "kxstatus: mode %dx%d, rotation %d, canvas %dx%d\n", PHYW, PHYH, s_rot, LOGW,
	        LOGH);

	drmModeEncoder* enc = NULL;
	if (s_conn->encoder_id)
		enc = drmModeGetEncoder(s_fd, s_conn->encoder_id);
	if (!enc)
	{
		for (int i = 0; i < s_conn->count_encoders && !enc; i++)
			enc = drmModeGetEncoder(s_fd, s_conn->encoders[i]);
	}
	if (!enc)
	{
		fprintf(stderr, "kxstatus: no encoder\n");
		return -1;
	}
	uint32_t crtc_id = enc->crtc_id;
	if (!crtc_id)
	{
		// Nothing is driving the connector right now (ES just released the
		// display): pick a CRTC the encoder can feed.
		for (int i = 0; i < s_res->count_crtcs; i++)
		{
			if (enc->possible_crtcs & (1u << i))
			{
				crtc_id = s_res->crtcs[i];
				break;
			}
		}
	}
	if (crtc_id)
		s_crtc = drmModeGetCrtc(s_fd, crtc_id);
	drmModeFreeEncoder(enc);
	if (!s_crtc)
	{
		fprintf(stderr, "kxstatus: no crtc\n");
		return -1;
	}

	for (int i = 0; i < 2; i++)
	{
		struct drm_mode_create_dumb creq = {0};
		creq.width = PHYW;
		creq.height = PHYH;
		creq.bpp = 32;
		if (drmIoctl(s_fd, DRM_IOCTL_MODE_CREATE_DUMB, &creq) < 0)
		{
			fprintf(stderr, "kxstatus: create dumb: %s\n", strerror(errno));
			return -1;
		}
		s_handle[i] = creq.handle;
		s_pitch[i] = creq.pitch;
		s_size[i] = creq.size;

		if (drmModeAddFB(s_fd, PHYW, PHYH, 24, 32, s_pitch[i], s_handle[i], &s_fb[i]) != 0)
		{
			fprintf(stderr, "kxstatus: addfb\n");
			return -1;
		}

		struct drm_mode_map_dumb mreq = {0};
		mreq.handle = s_handle[i];
		if (drmIoctl(s_fd, DRM_IOCTL_MODE_MAP_DUMB, &mreq) < 0)
		{
			fprintf(stderr, "kxstatus: map dumb: %s\n", strerror(errno));
			return -1;
		}
		s_map[i] = mmap(NULL, s_size[i], PROT_READ | PROT_WRITE, MAP_SHARED, s_fd, mreq.offset);
		if (s_map[i] == MAP_FAILED)
		{
			fprintf(stderr, "kxstatus: mmap: %s\n", strerror(errno));
			return -1;
		}
	}
	return 0;
}

static void drm_teardown(void)
{
	if (s_fd < 0)
		return;
	if (s_crtc)
		drmModeSetCrtc(s_fd, s_crtc->crtc_id, 0, 0, 0, NULL, 0, NULL);
	for (int i = 0; i < 2; i++)
	{
		if (s_map[i] && s_map[i] != MAP_FAILED)
			munmap(s_map[i], s_size[i]);
		if (s_fb[i])
			drmModeRmFB(s_fd, s_fb[i]);
		if (s_handle[i])
		{
			struct drm_mode_destroy_dumb dreq = {0};
			dreq.handle = s_handle[i];
			drmIoctl(s_fd, DRM_IOCTL_MODE_DESTROY_DUMB, &dreq);
		}
	}
	drmDropMaster(s_fd);
	close(s_fd);
	s_fd = -1;
}

// Blit the landscape canvas into the portrait scanout buffer, turned 270 degrees
// clockwise (the same turn the games use on this panel).
static void blit_to(uint32_t* dst)
{
	for (int y = 0; y < LOGH; y++)
	{
		const uint32_t* row = s_canvas + (size_t)y * LOGW;
		for (int x = 0; x < LOGW; x++)
		{
			int bx, by;
			switch (s_rot)
			{
			case 90: // picture turned clockwise
				bx = LOGH - 1 - y;
				by = x;
				break;
			case 180:
				bx = LOGW - 1 - x;
				by = LOGH - 1 - y;
				break;
			case 270:
				bx = y;
				by = LOGW - 1 - x;
				break;
			default:
				bx = x;
				by = y;
				break;
			}
			dst[(size_t)by * PHYW + bx] = row[x];
		}
	}
}

static int read_status(const char* path, char lines[][96], int max_lines, int* percent)
{
	*percent = -1;
	int count = 0;
	FILE* fp = fopen(path, "r");
	if (!fp)
		return 0;
	char buf[192];
	while (fgets(buf, sizeof(buf), fp))
	{
		size_t n = strlen(buf);
		while (n > 0 && (buf[n - 1] == '\n' || buf[n - 1] == '\r'))
			buf[--n] = 0;
		if (n == 0)
			continue;

		if (n >= 2 && buf[n - 1] == '%')
		{
			char* end = NULL;
			long v = strtol(buf, &end, 10);
			if (end != buf && end[0] == '%' && end[1] == 0 && v >= 0 && v <= 100)
			{
				*percent = (int)v;
				continue; // shown as the bar
			}
		}
		if (count < max_lines)
			snprintf(lines[count++], 96, "%s", buf);
	}
	fclose(fp);
	return count;
}

int main(int argc, char** argv)
{
	const char* status_path = (argc > 1) ? argv[1] : "/tmp/kxstatus.txt";

	struct sigaction sa;
	memset(&sa, 0, sizeof(sa));
	sa.sa_handler = on_signal;
	sigaction(SIGTERM, &sa, NULL);
	sigaction(SIGINT, &sa, NULL);
	sigaction(SIGHUP, &sa, NULL);

	if (drm_setup() != 0)
	{
		drm_teardown();
		return 1;
	}

	const time_t started = time(NULL);
	int first = 1;
	int spin = 0;

	while (!s_stop)
	{
		char lines[8][96];
		int percent = -1;
		const int count = read_status(status_path, lines, 8, &percent);

		memset(s_canvas, 0, (size_t)LOGW * LOGH * sizeof(uint32_t));
		fill_rect(0, 0, LOGW, LOGH, COLOR_BG);

		int y = 96;
		if (count == 0)
		{
			draw_text(80, y, "Working...", COLOR_TITLE);
			y += 56;
			const char spin_chars[] = {'|', '/', '-', '\\'};
			char spin_buf[2] = {spin_chars[spin++ & 3], 0};
			draw_text(80, y, spin_buf, COLOR_DIM);
		}
		else
		{
			for (int i = 0; i < count; i++)
			{
				draw_text(80, y, lines[i], (i == 0) ? COLOR_TITLE : COLOR_TEXT);
				y += (i == 0) ? 56 : 44;
				if (y > LOGH - 180)
					break;
			}
		}

		// Progress bar along the bottom when the job reports a percentage.
		if (percent >= 0)
		{
			const int bx = 80, by = LOGH - 120, bw = LOGW - 160, bh = 28;
			fill_rect(bx, by, bw, bh, COLOR_BAR_BG);
			fill_rect(bx, by, (int)((long)bw * percent / 100), bh, COLOR_BAR);
			char pbuf[16];
			snprintf(pbuf, sizeof(pbuf), "%d%%", percent);
			draw_text(bx, by - 44, pbuf, COLOR_TEXT);
		}
		else
		{
			// Elapsed seconds keep the screen visibly alive while 3dsdec works.
			char tbuf[64];
			snprintf(tbuf, sizeof(tbuf), "%ld s", (long)(time(NULL) - started));
			draw_text(80, LOGH - 88, tbuf, COLOR_DIM);
		}

		blit_to((uint32_t*)s_map[s_cur]);

		if (first)
		{
			drmModeSetCrtc(s_fd, s_crtc->crtc_id, s_fb[s_cur], 0, 0, &s_conn->connector_id, 1, &s_mode);
			first = 0;
		}
		else
		{
			s_flip_done = 0;
			if (drmModePageFlip(s_fd, s_crtc->crtc_id, s_fb[s_cur], DRM_MODE_PAGE_FLIP_EVENT, NULL) == 0)
			{
				fd_set fds;
				FD_ZERO(&fds);
				FD_SET(s_fd, &fds);
				struct timeval tv = {0, 120000};
				if (select(s_fd + 1, &fds, NULL, NULL, &tv) > 0)
				{
					drmEventContext ev;
					memset(&ev, 0, sizeof(ev));
					ev.version = 2;
					ev.page_flip_handler = flip_handler;
					drmHandleEvent(s_fd, &ev);
				}
			}
			else
			{
				drmModeSetCrtc(s_fd, s_crtc->crtc_id, s_fb[s_cur], 0, 0, &s_conn->connector_id, 1, &s_mode);
			}
		}
		s_cur ^= 1;

		usleep(400000);
	}

	free(s_canvas);
	drm_teardown();
	return 0;
}
