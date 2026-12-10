// What a protected route should do for a given auth status.
//   'wait'  -> auth is still being restored (page reload), show a placeholder
//   'login' -> not an admin: go to /login (remembering where we were going)
//   'allow' -> render the admin page
export function guardDecision(status) {
  if (status === 'loading') return 'wait'
  return status === 'signedIn' ? 'allow' : 'login'
}
