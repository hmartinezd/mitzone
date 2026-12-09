'use strict';

const profilePath = /^\/mitzone\/profile\/([0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12})$/;
const token = profilePath.exec(location.pathname)?.[1];
if (token && !location.search && !location.hash) {
  const open = document.getElementById('open-profile');
  open.href = 'mitzone://profile/' + token;
  open.hidden = false;
}
